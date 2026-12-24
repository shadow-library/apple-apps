/// Finding a text in another in time that grows with their lengths and not with their product, whatever the texts are.
enum FormulaSearch {
  /// Where the part starts, by characters, each place after the end of the one before.
  static func places(of part: [Character], in text: [Character], limit: Int = .max) -> [Int] {
    guard let first = part.first, part.count <= text.count else { return [] }
    var fallbacks = [0]
    var matched = 0
    for character in part.dropFirst() {
      while matched > 0, part[matched] != character { matched = fallbacks[matched - 1] }
      if part[matched] == character { matched += 1 }
      fallbacks.append(matched)
    }
    var places = [Int]()
    matched = 0
    for (index, character) in text.enumerated() {
      if matched == 0, character != first { continue }
      while matched > 0, part[matched] != character { matched = fallbacks[matched - 1] }
      if part[matched] == character { matched += 1 }
      guard matched == part.count else { continue }
      places.append(index + 1 - part.count)
      matched = 0
      if places.count == limit { break }
    }
    return places
  }

  /// The pieces between those places.
  static func pieces(of text: [Character], separatedBy part: [Character], limit: Int = .max) -> [ArraySlice<Character>] {
    var pieces = [ArraySlice<Character>]()
    var start = 0
    for place in places(of: part, in: text, limit: limit) {
      pieces.append(text[start..<place])
      start = place + part.count
    }
    return pieces + [text[start...]]
  }
}

/// A pattern for a whole text: `*` stands for any characters or none, `?` for exactly one, and a backslash makes the character after it stand for itself.
struct FormulaPattern {
  enum Part: Hashable {
    case character(Character)
    case one
    case any
  }

  let parts: [Part]

  init(_ text: String) {
    var parts = [Part]()
    var isEscaped = false
    for character in text {
      if isEscaped {
        parts.append(.character(character))
        isEscaped = false
      } else if character == "\\" {
        isEscaped = true
      } else {
        parts.append(character == "*" ? .any : character == "?" ? .one : .character(character))
      }
    }
    if isEscaped { parts.append(.character("\\")) }
    self.parts = parts
  }

  /// What each `*` and `?` stands for, each `*` as little as it can; nil when the text does not fit. `spend` is told of the work, which can grow with the product of
  /// the lengths, and can end it.
  func pieces(in text: [Character], spend: (Int) throws(FormulaFailure) -> Void) throws(FormulaFailure) -> [ArraySlice<Character>]? {
    var pieces = [Range<Int>]()
    var (place, index) = (0, 0)
    var retry: (place: Int, index: Int, pieces: Int)?
    var work = 0
    while index < text.count || place < parts.count {
      work += 1
      if work.isMultiple(of: 64) { try spend(1) }
      if place < parts.count {
        switch parts[place] {
        case .any:
          retry = (place, index, pieces.count)
          pieces.append(index..<index)
          place += 1
          continue
        case .one where index < text.count:
          pieces.append(index..<index + 1)
          (place, index) = (place + 1, index + 1)
          continue
        case .character(let character) where index < text.count && text[index] == character:
          (place, index) = (place + 1, index + 1)
          continue
        default: break
        }
      }
      guard let last = retry, last.index < text.count else { return nil }
      let start = pieces[last.pieces].lowerBound
      pieces.removeSubrange(last.pieces...)
      pieces.append(start..<last.index + 1)
      retry = (last.place, last.index + 1, last.pieces)
      (place, index) = (last.place + 1, last.index + 1)
    }
    return pieces.map { text[$0] }
  }
}
