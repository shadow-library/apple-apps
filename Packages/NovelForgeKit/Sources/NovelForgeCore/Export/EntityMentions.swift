import Foundation
import ShadowReading

/// Where the story first names an entry, so a reading app can hold its picture back until a reader has got that far.
struct EntityMentions {
  private static let articles: Set<String> = ["the", "a", "an"]
  private static let titles: Set<String> = [
    "captain", "commander", "dame", "doctor", "elder", "father", "general", "grandmaster", "king", "lady", "lord", "madam", "master", "miss", "mister", "mother", "old",
    "prince", "princess", "professor", "queen", "saint", "sir", "sister", "brother", "young",
  ]

  private let chapters: [(number: Int, text: String)]

  init(chapters: [ExportChapter]) {
    self.chapters = chapters.map { ($0.number, $0.content.lowercased()) }
  }

  /// An entry the chapters never name counts as met only at the last of them, so its picture gives nothing away early.
  func firstChapter(naming name: String, isCharacter: Bool) -> Int? {
    let names = Self.names(of: name, isCharacter: isCharacter)
    return chapters.first { chapter in names.contains { Self.mentions($0, in: chapter.text) } }?.number ?? chapters.last?.number
  }

  private static func names(of name: String, isCharacter: Bool) -> [String] {
    var words = name.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    if let first = words.first, words.count > 1, articles.contains(first) { words.removeFirst() }
    let whole = words.joined(separator: " ")
    guard isCharacter, words.count > 1 else { return [whole] }
    return [whole] + words.filter { $0.count >= 3 && !titles.contains($0) && !articles.contains($0) && $0.first?.isLetter == true }
  }

  private static func mentions(_ name: String, in text: String) -> Bool {
    guard let first = name.first else { return false }
    let isWide = CJK.isWide(first)
    var start = text.startIndex
    while let found = text.range(of: name, range: start..<text.endIndex) {
      if isWide { return true }
      let isOpen = found.lowerBound == text.startIndex || !isWordCharacter(text[text.index(before: found.lowerBound)])
      let isClosed = found.upperBound == text.endIndex || !isWordCharacter(text[found.upperBound])
      if isOpen, isClosed { return true }
      start = found.upperBound
    }
    return false
  }

  private static func isWordCharacter(_ character: Character) -> Bool { character.isLetter || character.isNumber }
}
