import FolioCore
import Foundation

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// What a stretch of words is in the block, beside the font and the color that show it. Reading a text back uses only this, so nothing depends on how it looks. It is
/// an object because attributed strings compare their attributes as objects.
nonisolated final class InlineStyleMark: NSObject {
  let style: InlineStyle

  init(_ style: InlineStyle) {
    self.style = style
  }

  override func isEqual(_ object: Any?) -> Bool { (object as? InlineStyleMark)?.style == style }
  override var hash: Int { style.hashValue }
}

extension NSAttributedString.Key {
  nonisolated static let inlineStyle = NSAttributedString.Key("com.shadow.apps.folio.style")
}

/// Between the text of a block and what a text view holds, both ways and without losing anything.
struct BlockTextRendering {
  let theme: BlockTextTheme
  var isEditable = true
  let look: (InlineSpan) -> MentionLook

  func attributed(_ text: RichText) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for piece in theme.style.matches.pieces(of: text) {
      let words = attributed(piece.span)
      if let mark = piece.mark { words.addAttributes(attributes(for: mark), range: NSRange(location: 0, length: words.length)) }
      result.append(words)
    }
    return result
  }

  func attributes(for style: InlineStyle) -> [NSAttributedString.Key: Any] {
    let ink = theme.color(theme.inkToken(for: style))
    var attributes: [NSAttributedString.Key: Any] = [
      .inlineStyle: InlineStyleMark(style), .font: theme.font(for: style.marks), .foregroundColor: ink, .paragraphStyle: theme.paragraph,
    ]
    if let ground = theme.groundToken(for: style) { attributes[.backgroundColor] = theme.color(ground.token, opacity: ground.opacity) }
    if theme.isUnderlined(style) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
    if theme.isStruck(style) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
    if !isEditable, style.target != nil { markAsLink(&attributes) }
    #if canImport(UIKit)
      // VoiceOver can go through a text view by its paragraphs, where the view's own traits are not heard.
      if case .heading(let level) = theme.style.role { attributes[.accessibilityTextHeadingLevel] = level }
    #endif
    return attributes
  }

  private func attributes(for mark: BlockTextMatches.Mark) -> [NSAttributedString.Key: Any] {
    let ground = theme.groundToken(for: mark)
    var attributes: [NSAttributedString.Key: Any] = [.backgroundColor: theme.color(ground.token, opacity: ground.opacity)]
    if mark == .current { attributes[.underlineStyle] = NSUnderlineStyle.thick.rawValue }
    return attributes
  }

  private func attributed(_ span: InlineSpan) -> NSMutableAttributedString {
    var attributes = attributes(for: span.style)
    guard span.style.isMention else { return NSMutableAttributedString(string: span.text, attributes: attributes) }
    let attachment = MentionAttachment(span, look: look(span), theme: theme)
    #if canImport(UIKit)
      attachment.accessibilityLabel = attachment.look.title
    #endif
    attributes[.attachment] = attachment
    attributes[.underlineStyle] = nil
    attributes[.strikethroughStyle] = nil
    return NSMutableAttributedString(string: Self.placeholder, attributes: attributes)
  }

  /// Where the text can only be read, a link answers to a tap or a click. While it is edited the system's own link would only put a caret in the way.
  private func markAsLink(_ attributes: inout [NSAttributedString.Key: Any]) {
    #if canImport(UIKit)
      // The view looks up what is at the place of the tap; the address is never opened.
      attributes[.link] = URL(filePath: "/")
    #else
      attributes[.cursor] = NSCursor.pointingHand
    #endif
  }

  private static let placeholder = "\u{FFFC}"

  /// The block's text as a text view holds it now. Words that came without a style of ours, such as those the system puts in, are taken as typed; a picture the system
  /// put in is dropped.
  static func text(in string: NSAttributedString, typed: InlineStyle = .plain) -> RichText {
    var spans = [InlineSpan]()
    string.enumerateAttributes(in: NSRange(location: 0, length: string.length)) { attributes, range, _ in
      if let mention = attributes[.attachment] as? MentionAttachment { return spans.append(contentsOf: repeatElement(mention.span, count: range.length)) }
      guard attributes[.attachment] == nil else { return }
      let marked = (attributes[.inlineStyle] as? InlineStyleMark)?.style
      let style = if let marked, !marked.isMention { marked } else { typed }
      spans.append(InlineSpan(string.attributedSubstring(from: range).string, style))
    }
    return RichText(spans)
  }

  /// Whether anything in it has no style of ours and has to be set anew.
  static func hasForeignParts(_ string: NSAttributedString) -> Bool {
    var isForeign = false
    string.enumerateAttributes(in: NSRange(location: 0, length: string.length)) { attributes, _, stop in
      let isOurs = attributes[.attachment].map { $0 is MentionAttachment } ?? ((attributes[.inlineStyle] as? InlineStyleMark)?.style.isMention == false)
      guard !isOurs else { return }
      isForeign = true
      stop.pointee = true
    }
    return isForeign
  }
}
