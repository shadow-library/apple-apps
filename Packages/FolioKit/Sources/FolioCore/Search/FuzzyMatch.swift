import Foundation

/// A title ready for matching: its folded characters, where each came from and which begin a word.
struct FoldedText: Sendable, Equatable {
  private(set) var scalars: [UInt32] = []
  /// The UTF-16 range of the character each one came from.
  private(set) var origins: [Range<Int>] = []
  private(set) var startsWord: [Bool] = []
  /// One bit for each character that is in it, some sharing a bit, for passing over most titles at once.
  private(set) var mask: UInt64 = 0

  init(_ text: String) {
    var offset = 0
    var previous: Character?
    for character in text {
      let end = offset + character.utf16.count
      let isStart = Self.startsWord(character, after: previous)
      var isFirst = true
      func add(_ scalar: UInt32) {
        scalars.append(scalar)
        origins.append(offset..<end)
        startsWord.append(isStart && isFirst)
        mask |= 1 << UInt64(scalar & 63)
        isFirst = false
      }
      if let ascii = character.asciiValue {
        add(UInt32((0x41...0x5A).contains(ascii) ? ascii | 0x20 : ascii))
      } else {
        for scalar in SearchFolding.folded(String(character)).unicodeScalars { add(scalar.value) }
      }
      offset = end
      previous = character
    }
  }

  /// The words, as ranges of `scalars`.
  var words: [Range<Int>] {
    let starts = startsWord.indices.filter { startsWord[$0] }
    return zip(starts, starts.dropFirst() + [scalars.count]).map { start, next in
      start..<((start..<next).first { !Self.isWordCharacter(scalars[$0]) } ?? next)
    }
  }

  func ranges(of matched: [Int]) -> [Range<Int>] { SearchFolding.merged(matched.map { origins[$0] }) }

  static func isWordCharacter(_ scalar: UInt32) -> Bool {
    guard let scalar = Unicode.Scalar(scalar) else { return false }
    return scalar.properties.isAlphabetic || scalar.properties.numericType != nil
  }

  private static func startsWord(_ character: Character, after previous: Character?) -> Bool {
    guard character.isLetter || character.isNumber else { return false }
    guard let previous, previous.isLetter || previous.isNumber else { return true }
    return (previous.isLowercase && character.isUppercase) || (previous.isLetter && character.isNumber)
  }
}

/// What was typed into the command palette, compared with titles. Scores are in steps of a hundred for each way of matching, so that a better way always comes
/// first and only what is close is told apart by the rest.
struct FuzzyQuery: Sendable {
  private let phrase: FoldedText
  private let letters: [UInt32]
  private let words: [[UInt32]]
  private let mask: UInt64

  init(_ text: String) {
    let words = text.split(whereSeparator: \.isWhitespace)
    phrase = FoldedText(words.joined(separator: " "))
    self.words = words.map { FoldedText(String($0)).scalars }
    letters = self.words.flatMap(\.self)
    mask = letters.reduce(0) { $0 | 1 << UInt64($1 & 63) }
  }

  var isEmpty: Bool { letters.isEmpty }

  /// Nil when the title does not match as it is typed.
  func score(_ title: FoldedText) -> Int? {
    guard title.mask & mask == mask else { return nil }
    return match(title)?.score
  }

  func ranges(in title: FoldedText) -> [Range<Int>] { title.ranges(of: match(title)?.matched ?? []) }

  /// How well a title matches when a word has a letter wrong, missing, too many or swapped; two in a word of eight letters or more.
  func typoScore(_ title: FoldedText) -> Int? { typoMatch(title)?.score }

  func typoRanges(in title: FoldedText) -> [Range<Int>] { title.ranges(of: typoMatch(title)?.matched ?? []) }

  private func match(_ title: FoldedText) -> (score: Int, matched: [Int])? {
    if let start = Self.find(phrase.scalars, in: title) {
      let base = start == 0 ? (phrase.scalars.count == title.scalars.count ? 1000 : 900) : title.startsWord[start] ? 800 : 600
      return (base - Self.penalty(start, title.scalars.count - phrase.scalars.count), Array(start..<(start + phrase.scalars.count)))
    }
    if words.count > 1 {
      let starts = words.compactMap { Self.find($0, in: title) }
      if starts.count == words.count {
        let base = starts.allSatisfy { title.startsWord[$0] } ? 700 : 500
        return (base - Self.penalty(starts.min() ?? 0, title.scalars.count - letters.count), zip(starts, words).flatMap { $0..<($0 + $1.count) })
      }
    }
    return scattered(title)
  }

  /// The letters in order with others between them, worth more at the beginnings of words and side by side. Letters strewn over a long title do not count.
  private func scattered(_ title: FoldedText) -> (score: Int, matched: [Int])? {
    let count = title.scalars.count
    guard letters.count > 1, letters.count <= count else { return nil }
    let none = Int(Int32.min)
    var before = [Int](repeating: none, count: count)
    var steps = [[Int]]()
    for (index, letter) in letters.enumerated() {
      var row = [Int](repeating: none, count: count)
      var origin = [Int](repeating: -1, count: count)
      var best = (score: none, at: -1)
      for place in 0..<count {
        // The best end of the letters so far, losing a little with every character that is passed over.
        if index > 0, place > 1, before[place - 2] >= best.score { best = (before[place - 2], place - 2) }
        best.score -= 1
        guard title.scalars[place] == letter else { continue }
        let own = title.startsWord[place] ? 80 : 10
        if index == 0 {
          row[place] = own - min(place, 10)
          continue
        }
        let joined = place > 0 && before[place - 1] > none ? before[place - 1] + max(own, 60) : none
        let apart = best.at >= 0 && best.score > none / 2 ? best.score + own : none
        row[place] = max(joined, apart)
        origin[place] = joined >= apart ? place - 1 : best.at
      }
      steps.append(origin)
      before = row
    }
    guard let last = before.indices.max(by: { before[$0] < before[$1] }), before[last] >= letters.count * 32 else { return nil }
    var matched = [last]
    for origin in steps.dropFirst().reversed() { matched.append(origin[matched[matched.count - 1]]) }
    return (300 + min(before[last] * 180 / (letters.count * 80), 180) - Self.penalty(0, count - letters.count) / 2, matched.reversed())
  }

  private func typoMatch(_ title: FoldedText) -> (score: Int, matched: [Int])? {
    var matched = [Int]()
    var errors = 0
    let names = title.words
    for word in words {
      if let start = Self.find(word, in: title) {
        matched += start..<(start + word.count)
        continue
      }
      guard word.count >= 4 else { return nil }
      let allowed = word.count >= 8 ? 2 : 1
      let near = names.compactMap { name in Self.distance(word, title.scalars[name], atMost: allowed).map { (name, distance: $0) } }
      guard let best = near.min(by: { $0.distance < $1.distance }) else { return nil }
      matched += best.0
      errors += best.distance
    }
    return (200 - 40 * min(errors, 3) - Self.penalty(matched.min() ?? 0, title.scalars.count - letters.count) / 2, matched)
  }

  private static func penalty(_ start: Int, _ rest: Int) -> Int { min(start, 20) + min(max(rest, 0) / 2, 20) }

  /// The first place the word is at, one that begins a word before any other.
  private static func find(_ word: [UInt32], in title: FoldedText) -> Int? {
    guard let first = word.first, word.count <= title.scalars.count else { return nil }
    var inside: Int?
    for start in 0...(title.scalars.count - word.count) where title.scalars[start] == first {
      guard inside == nil || title.startsWord[start], word.indices.allSatisfy({ title.scalars[start + $0] == word[$0] }) else { continue }
      if title.startsWord[start] { return start }
      if inside == nil { inside = start }
    }
    return inside
  }

  /// The fewest letters to add, leave out, change or swap to get from the word to the other or to its beginning, since the word may not be typed to its end.
  private static func distance(_ word: [UInt32], _ other: ArraySlice<UInt32>, atMost allowed: Int) -> Int? {
    let other = Array(other.prefix(word.count + allowed))
    guard other.count + allowed >= word.count, let first = word.first, other.prefix(2).contains(first) else { return nil }
    var older = [Int]()
    var old = Array(0...other.count)
    for (row, letter) in word.enumerated() {
      var new = [row + 1]
      for (column, candidate) in other.enumerated() {
        var best = min(old[column] + (letter == candidate ? 0 : 1), old[column + 1] + 1, new[column] + 1)
        if row > 0, column > 0, letter == other[column - 1], word[row - 1] == candidate { best = min(best, older[column - 1] + 1) }
        new.append(best)
      }
      (older, old) = (old, new)
    }
    return old.min().flatMap { $0 <= allowed ? $0 : nil }
  }
}
