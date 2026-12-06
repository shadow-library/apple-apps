import Foundation
import ReaderCore
import ShadowDesignSystem
import SwiftUI

enum SnippetText {
  static func highlighted(_ snippet: SearchSnippet) -> AttributedString {
    highlighted(snippet.text, matches: snippet.matches, truncatedAtStart: snippet.isTruncatedAtStart, truncatedAtEnd: snippet.isTruncatedAtEnd)
  }

  /// `matches` are UTF-16 offsets; one outside the text or overlapping an earlier one is clamped or skipped rather than trusted.
  static func highlighted(_ text: String, matches: [Range<Int>], truncatedAtStart: Bool = false, truncatedAtEnd: Bool = false) -> AttributedString {
    var result = AttributedString(text)
    let utf16 = text.utf16
    var covered = 0
    for match in matches.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      let lower = max(match.lowerBound, covered, 0)
      let upper = min(match.upperBound, utf16.count)
      guard lower < upper else { continue }
      let start = String.Index(utf16Offset: lower, in: text)
      let end = String.Index(utf16Offset: upper, in: text)
      guard let range = Range(start..<end, in: result) else { continue }
      result[range].inlinePresentationIntent = .stronglyEmphasized
      result[range].foregroundColor = ShadowColor.accentText
      covered = upper
    }
    if truncatedAtStart { result = AttributedString("…") + result }
    if truncatedAtEnd { result += AttributedString("…") }
    return result
  }
}
