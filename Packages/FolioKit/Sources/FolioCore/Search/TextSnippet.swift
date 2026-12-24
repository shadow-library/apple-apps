import Foundation

/// A piece of a text around what was looked for, on one line. `matches` are UTF-16 offsets into `text` that never cut a character.
public struct TextSnippet: Sendable, Hashable {
  static let length = 140
  private static let lead = 30
  private static let slack = 12

  public let text: String
  public let matches: [Range<Int>]
  public let isCutAtStart: Bool
  public let isCutAtEnd: Bool

  init(_ text: String, terms: [String]) {
    self.init(text, matches: SearchFolding.merged(terms.flatMap { SearchFolding.ranges(of: $0, in: text, limit: 64) }))
  }

  /// `matches` are in order and do not overlap.
  init(_ text: String, matches: [Range<Int>]) {
    let units = text.utf16
    let anchor = matches.first.flatMap { units.index(units.startIndex, offsetBy: $0.lowerBound, limitedBy: units.endIndex) } ?? text.startIndex
    var start = text.index(anchor, offsetBy: -Self.lead, limitedBy: text.startIndex) ?? text.startIndex
    var end = text.index(start, offsetBy: Self.length, limitedBy: text.endIndex) ?? text.endIndex
    if end == text.endIndex { start = text.index(end, offsetBy: -Self.length, limitedBy: text.startIndex) ?? text.startIndex }
    if start > text.startIndex, let limit = text.index(start, offsetBy: Self.slack, limitedBy: anchor), let space = text[start..<limit].firstIndex(where: \.isWhitespace) {
      start = text.index(after: space)
    }
    if end < text.endIndex, let limit = text.index(end, offsetBy: -Self.slack, limitedBy: anchor), let space = text[limit..<end].lastIndex(where: \.isWhitespace) { end = space }
    let window = units.distance(from: units.startIndex, to: start)..<units.distance(from: units.startIndex, to: end)
    self.text = String(text[start..<end].flatMap { $0.isNewline || $0 == "\t" ? [Character](repeating: " ", count: $0.utf16.count) : [$0] })
    self.matches = matches.compactMap { match in
      let part = match.clamped(to: window)
      return part.isEmpty ? nil : (part.lowerBound - window.lowerBound)..<(part.upperBound - window.lowerBound)
    }
    isCutAtStart = start > text.startIndex
    isCutAtEnd = end < text.endIndex
  }
}
