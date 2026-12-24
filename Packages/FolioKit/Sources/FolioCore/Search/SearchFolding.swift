import Foundation

/// How words are compared when the owner looks for them: letter case, accents and width make no difference.
enum SearchFolding {
  static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
  /// The shortest term the trigram index can find.
  static let indexedLength = 3

  static func folded(_ text: String) -> String { text.folding(options: options, locale: nil).precomposedStringWithCanonicalMapping }

  static func contains(_ text: String, _ term: String) -> Bool { asciiContains(text, term) ?? (text.range(of: term, options: options) != nil) }

  /// Whether the index holds the term. It counts code points without their accents, so a word of two Chinese or Korean characters is too short for it.
  static func isIndexed(_ term: String) -> Bool {
    term.precomposedStringWithCanonicalMapping.unicodeScalars.count { $0.properties.generalCategory != .nonspacingMark } >= indexedLength
  }

  /// Where the term is in the text, in UTF-16 offsets that never cut a character, one after the other.
  static func ranges(of term: String, in text: String, options: String.CompareOptions = options, limit: Int = .max) -> [Range<Int>] {
    guard !term.isEmpty else { return [] }
    let string = text as NSString
    var ranges = [Range<Int>]()
    var from = 0
    while from < string.length, ranges.count < limit {
      let found = string.range(of: term, options: options, range: NSRange(location: from, length: string.length - from))
      guard found.location != NSNotFound, found.length > 0 else { break }
      let range = snapped(found.location..<(found.location + found.length), in: text)
      if range.lowerBound >= ranges.last?.upperBound ?? 0 { ranges.append(range) }
      from = max(range.upperBound, found.location + 1)
    }
    return ranges
  }

  /// Joins ranges that touch or overlap, in order.
  static func merged(_ ranges: [Range<Int>]) -> [Range<Int>] {
    ranges.sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }.reduce(into: []) { merged, range in
      guard let last = merged.last, range.lowerBound <= last.upperBound else { return merged.append(range) }
      merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
    }
  }

  private static func snapped(_ range: Range<Int>, in text: String) -> Range<Int> {
    let units = text.utf16
    let lower = units.index(units.startIndex, offsetBy: range.lowerBound)
    let upper = units.index(lower, offsetBy: range.count)
    let start = String.Index(lower, within: text) ?? text.rangeOfComposedCharacterSequence(at: lower).lowerBound
    let end = String.Index(upper, within: text) ?? text.rangeOfComposedCharacterSequence(at: upper).upperBound
    return start == lower && end == upper ? range : units.distance(from: units.startIndex, to: start)..<units.distance(from: units.startIndex, to: end)
  }

  /// Nil when either has a character that folding may change in another way than by letter case.
  private static func asciiContains(_ text: String, _ term: String) -> Bool? {
    let answer = text.utf8.withContiguousStorageIfAvailable { text in
      term.utf8.withContiguousStorageIfAvailable { term -> Bool? in
        guard let first = term.first, term.allSatisfy({ $0 < 0x80 }), text.allSatisfy({ $0 < 0x80 }) else { return nil }
        guard text.count >= term.count else { return false }
        return (0...(text.count - term.count)).contains { start in
          lowercased(text[start]) == lowercased(first) && term.indices.allSatisfy { lowercased(text[start + $0]) == lowercased(term[$0]) }
        }
      }
    }
    return (answer ?? nil) ?? nil
  }

  private static func lowercased(_ byte: UInt8) -> UInt8 { (0x41...0x5A).contains(byte) ? byte | 0x20 : byte }
}
