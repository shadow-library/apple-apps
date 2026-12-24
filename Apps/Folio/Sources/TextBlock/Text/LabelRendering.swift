import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The text of a block for a label: words only, so a picture that is a page's icon gives way to none.
struct LabelRendering {
  let theme: BlockTextTheme
  let looks: [InlineSpan: MentionLook]

  func attributed(_ text: RichText) -> AttributedString {
    theme.style.matches.pieces(of: text).reduce(into: AttributedString()) { result, piece in
      var words = attributed(piece.span)
      if let mark = piece.mark {
        let ground = theme.groundToken(for: mark)
        words.backgroundColor = ground.token.color.opacity(ground.opacity)
        if mark == .current { words.underlineStyle = Text.LineStyle(pattern: .solid) }
      }
      result.append(words)
    }
  }

  private func attributed(_ span: InlineSpan) -> AttributedString {
    var result = AttributedString(words(of: span))
    result.font = theme.label(for: span.style.marks)
    result.foregroundColor = theme.inkToken(for: span.style).color
    if let ground = theme.groundToken(for: span.style) { result.backgroundColor = ground.token.color.opacity(ground.opacity) }
    if theme.isUnderlined(span.style) { result.underlineStyle = .single }
    if theme.isStruck(span.style) { result.strikethroughStyle = .single }
    return result
  }

  private func words(of span: InlineSpan) -> String {
    guard span.style.isMention, let look = looks[span] else { return span.text }
    return if case .emoji(let emoji) = look.icon { "\(emoji)\u{A0}\(look.title)" } else { look.title }
  }
}
