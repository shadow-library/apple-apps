import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// Words with what was found in them marked, by weight as well as color.
nonisolated enum MatchText {
  static func attributed(_ snippet: TextSnippet, tint: Color? = ShadowColor.accentText) -> AttributedString {
    var text = attributed(snippet.text, snippet.matches, tint: tint)
    if snippet.isCutAtStart { text = AttributedString("…") + text }
    if snippet.isCutAtEnd { text += AttributedString("…") }
    return text
  }

  /// `matches` are UTF-16 offsets; one outside the text or over an earlier one is cut to what is left of it.
  static func attributed(_ text: String, _ matches: [Range<Int>], tint: Color? = ShadowColor.accentText) -> AttributedString {
    var result = AttributedString(text)
    let length = text.utf16.count
    var covered = 0
    for match in matches.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      let lower = max(match.lowerBound, covered)
      let upper = min(match.upperBound, length)
      guard lower < upper else { continue }
      covered = upper
      guard let range = Range(String.Index(utf16Offset: lower, in: text)..<String.Index(utf16Offset: upper, in: text), in: result) else { continue }
      result[range].inlinePresentationIntent = .stronglyEmphasized
      if let tint { result[range].foregroundColor = tint }
    }
    return result
  }
}
