import CoreGraphics
import FolioCore
import Foundation
import ShadowDesignSystem

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// A mention inside a text view: one character, so that the caret, the Delete key and a selection can only take all of it. It draws its icon and title itself, and
/// shortens the title when a line is too narrow for it.
nonisolated final class MentionAttachment: NSTextAttachment {
  let span: InlineSpan
  let look: MentionLook
  private let theme: BlockTextTheme
  private let natural: CGSize
  private var drawn: BlockTextImage?

  init(_ span: InlineSpan, look: MentionLook, theme: BlockTextTheme) {
    self.span = span
    self.look = look
    self.theme = theme
    let font = Self.font(theme, span.style)
    let words = NSAttributedString(string: look.title, attributes: [.font: font]).size()
    natural = CGSize(width: ceil(words.width) + (look.icon == nil ? 0 : Self.iconSide(font) + Self.gap(font)), height: ceil(font.ascender - font.descender))
    super.init(data: nil, ofType: nil)
    bounds = CGRect(x: 0, y: font.descender, width: natural.width, height: natural.height)
    image = drawing(of: natural)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  /// The places of mentions, which rewriting tools leave as they are.
  static func ranges(in string: NSAttributedString, _ range: NSRange) -> [NSRange] {
    var ranges = [NSRange]()
    string.enumerateAttribute(.attachment, in: range) { value, range, _ in if value is MentionAttachment { ranges.append(range) } }
    return ranges
  }

  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect { fitted(proposedLineFragment.width) }

  override func attachmentBounds(
    for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint, characterIndex charIndex: Int
  ) -> CGRect { fitted(lineFrag.width) }

  override func image(for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?) -> BlockTextImage? {
    drawing(of: bounds.size)
  }

  override func image(forBounds imageBounds: CGRect, textContainer: NSTextContainer?, characterIndex charIndex: Int) -> BlockTextImage? { drawing(of: imageBounds.size) }

  private func fitted(_ width: CGFloat) -> CGRect {
    // A line that has no width yet says nothing about how much there will be.
    let limit = width >= natural.height * 2 ? width : natural.width
    return CGRect(x: 0, y: bounds.minY, width: min(natural.width, limit), height: natural.height)
  }

  private func drawing(of size: CGSize) -> BlockTextImage? {
    guard size.width > 0, size.height > 0 else { return nil }
    if let drawn, drawn.size == size { return drawn }
    #if canImport(UIKit)
      let image = UIGraphicsImageRenderer(size: size).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    #else
      let image = NSImage(size: size, flipped: true) { [self] rect in
        draw(in: rect)
        return true
      }
      image.accessibilityDescription = look.title
    #endif
    drawn = image
    return image
  }

  private func draw(in rect: CGRect) {
    let font = Self.font(theme, span.style)
    var words = rect
    if let icon = look.icon {
      let side = Self.iconSide(font)
      let box = CGRect(x: rect.minX, y: rect.minY + ((rect.height - side) / 2).rounded(), width: side, height: side)
      draw(icon, in: box, font: font)
      words.origin.x += side + Self.gap(font)
      words.size.width -= side + Self.gap(font)
    }
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingTail
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .paragraphStyle: paragraph]
    if isPage {
      attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
      attributes[.underlineColor] = theme.color(.borderStrong)
    }
    if theme.isStruck(span.style) || look.standing != .live {
      attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
      attributes[.strikethroughColor] = ink
    }
    NSAttributedString(string: look.title, attributes: attributes).draw(with: words, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
  }

  private func draw(_ icon: MentionLook.Icon, in box: CGRect, font: BlockTextFont) {
    switch icon {
    case .emoji(let text):
      let sign = NSAttributedString(string: text, attributes: [.font: BlockTextFont.systemFont(ofSize: box.height * 0.86)])
      let size = sign.size()
      sign.draw(at: CGPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
    case .symbol(let name, let color): drawSymbol(name, theme.color(color.map { FolioPalette.token($0) } ?? .textSecondary), in: box)
    case .picture(let picture):
      #if canImport(UIKit)
        UIImage(cgImage: picture.image).draw(in: box)
      #else
        NSImage(cgImage: picture.image, size: box.size).draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      #endif
    }
  }

  private func drawSymbol(_ name: String, _ color: BlockTextColor, in box: CGRect) {
    #if canImport(UIKit)
      let configuration = UIImage.SymbolConfiguration(pointSize: box.height * 0.8, weight: .medium)
      guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal) else { return }
      symbol.draw(in: Self.centered(symbol.size, in: box))
    #else
      let configuration = NSImage.SymbolConfiguration(pointSize: box.height * 0.8, weight: .medium).applying(NSImage.SymbolConfiguration(paletteColors: [color]))
      guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
      symbol.draw(in: Self.centered(symbol.size, in: box), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    #endif
  }

  private var isPage: Bool {
    switch span.style.target {
    case .page, .block: true
    case .date, .url, nil: false
    }
  }

  private var ink: BlockTextColor {
    switch look.standing {
    case .live: theme.color(theme.inkToken(for: span.style))
    case .trashed: theme.color(.textSecondary)
    case .absent: theme.color(.textTertiary)
    }
  }

  private static func font(_ theme: BlockTextTheme, _ style: InlineStyle) -> BlockTextFont { theme.font(for: style.marks.subtracting(.code)) }
  private static func iconSide(_ font: BlockTextFont) -> CGFloat { (font.pointSize * 1.05).rounded() }
  private static func gap(_ font: BlockTextFont) -> CGFloat { (font.pointSize * 0.22).rounded() }

  private static func centered(_ size: CGSize, in box: CGRect) -> CGRect {
    let scale = min(box.width / max(size.width, 1), box.height / max(size.height, 1), 1)
    let shown = CGSize(width: size.width * scale, height: size.height * scale)
    return CGRect(x: box.midX - shown.width / 2, y: box.midY - shown.height / 2, width: shown.width, height: shown.height)
  }
}
