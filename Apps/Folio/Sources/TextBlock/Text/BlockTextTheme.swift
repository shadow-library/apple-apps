import FolioCore
import ShadowDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit

  typealias BlockTextFont = UIFont
  typealias BlockTextColor = UIColor
  typealias BlockTextImage = UIImage
#else
  import AppKit

  typealias BlockTextFont = NSFont
  typealias BlockTextColor = NSColor
  typealias BlockTextImage = NSImage
#endif

/// How the words of a block look in one window: its style with the text size and the appearance the window has. Colors are those of this appearance, so a text view
/// is set anew when it changes.
nonisolated struct BlockTextTheme: Hashable {
  var style: BlockTextStyle
  var textSize = DynamicTypeSize.large
  var scheme = ColorScheme.light
  var isHighContrast = false

  var isCode: Bool { style.role == .code }

  /// The size of plain words in this block.
  var size: CGFloat { (scaled(Self.bodySize * roleScale) * (style.isSmall ? 0.88 : 1) * 2).rounded() / 2 }

  var font: BlockTextFont { font(for: []) }

  /// What the page lines a bullet or a checkbox up with.
  var firstBaseline: CGFloat { font.ascender }

  var lineSpacing: CGFloat {
    let share: CGFloat =
      switch style.role {
      case .body, .quote: 0.24
      case .code: 0.28
      case .heading, .caption, .cell, .headerCell: 0.12
      }
    return (size * share).rounded()
  }

  func font(for marks: TextMarks) -> BlockTextFont {
    let points = size(for: marks)
    let weight = weight(marks).platform
    let font = isMono(marks) ? BlockTextFont.monospacedSystemFont(ofSize: points, weight: weight) : BlockTextFont.systemFont(ofSize: points, weight: weight)
    return font.set(isSerif: isSerif(marks), isItalic: marks.contains(.italic))
  }

  /// The same font for words that SwiftUI draws. Its size is scaled already.
  func label(for marks: TextMarks) -> Font {
    let font = Font.system(size: size(for: marks), weight: weight(marks).label, design: isMono(marks) ? .monospaced : isSerif(marks) ? .serif : .default)
    return marks.contains(.italic) ? font.italic() : font
  }

  func color(_ token: ShadowColorToken, opacity: Double = 1) -> BlockTextColor { color(.plain(token), opacity: opacity) }

  func color(_ ink: FolioInk, opacity: Double = 1) -> BlockTextColor {
    let rgba = ink.rgba(for: scheme, increasedContrast: isHighContrast)
    #if canImport(UIKit)
      return BlockTextColor(red: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha * opacity)
    #else
      return BlockTextColor(srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha * opacity)
    #endif
  }

  /// The color words take: their own, that of a link, or the block's.
  func ink(for inline: InlineStyle) -> FolioInk {
    if style.isDone { return .plain(.textSecondary) }
    if let color = inline.color { return FolioPalette.ink(color) }
    if case .url = inline.target { return .plain(.accentText) }
    if let color = style.color { return FolioPalette.ink(color) }
    return .plain(style.role == .caption ? .textSecondary : .textPrimary)
  }

  /// What lies under words: a highlight, or the well of inline code.
  func groundToken(for inline: InlineStyle) -> (token: ShadowColorToken, opacity: Double)? {
    if let highlight = inline.highlight { return (FolioPalette.token(highlight), FolioPalette.tintOpacity * 1.5) }
    return inline.marks.contains(.code) && !isCode ? (.fillTrack, 1) : nil
  }

  /// What find in page lays under the words it found. The one the owner is at is underlined as well, so that it does not differ by color alone.
  func groundToken(for mark: BlockTextMatches.Mark) -> (token: ShadowColorToken, opacity: Double) { (FolioPalette.token(.yellow), mark == .current ? 0.5 : 0.28) }

  func isStruck(_ inline: InlineStyle) -> Bool { style.isDone || inline.marks.contains(.strikethrough) }

  func isUnderlined(_ inline: InlineStyle) -> Bool {
    if case .url = inline.target { return true }
    return inline.marks.contains(.underline)
  }

  var paragraph: NSParagraphStyle {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineSpacing = lineSpacing
    guard isCode else { return paragraph }
    paragraph.alignment = .left
    paragraph.baseWritingDirection = .leftToRight
    paragraph.tabStops = []
    paragraph.defaultTabInterval = (size * 0.6).rounded() * CGFloat(CodeIndent.width)
    return paragraph
  }

  private func isMono(_ marks: TextMarks) -> Bool { isCode || marks.contains(.code) || style.font == .mono }
  private func isSerif(_ marks: TextMarks) -> Bool { !isMono(marks) && style.font == .serif }

  /// Monospaced letters look larger than the words beside them.
  private func size(for marks: TextMarks) -> CGFloat { marks.contains(.code) && !isCode && style.font != .mono ? size * 0.92 : size }

  private func weight(_ marks: TextMarks) -> Weight {
    let isBold = marks.contains(.bold)
    return switch style.role {
    case .heading(1): isBold ? .heavy : .bold
    case .heading, .headerCell: isBold ? .bold : .semibold
    default: isBold ? .bold : .regular
    }
  }

  private enum Weight {
    case regular, semibold, bold, heavy

    var platform: BlockTextFont.Weight {
      switch self {
      case .regular: .regular
      case .semibold: .semibold
      case .bold: .bold
      case .heavy: .heavy
      }
    }

    var label: Font.Weight {
      switch self {
      case .regular: .regular
      case .semibold: .semibold
      case .bold: .bold
      case .heavy: .heavy
      }
    }
  }

  private var roleScale: CGFloat {
    switch style.role {
    case .body, .quote: 1
    case .heading(1): 1.65
    case .heading(2): 1.32
    case .heading: 1.14
    case .code: 0.88
    case .caption: 0.8
    case .cell, .headerCell: 0.94
    }
  }

  #if canImport(UIKit)
    private static let bodySize: CGFloat = 17

    private func scaled(_ size: CGFloat) -> CGFloat {
      let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(textSize))
      return UIFontMetrics(forTextStyle: metricsStyle).scaledValue(for: size, compatibleWith: traits)
    }

    /// Titles are large already, so they grow less than words do.
    private var metricsStyle: UIFont.TextStyle {
      switch style.role {
      case .heading(1): .title1
      case .heading(2): .title2
      case .heading: .title3
      case .caption: .caption1
      default: .body
      }
    }
  #else
    /// The Mac has no text size setting, and its body style is the size of a control.
    private static let bodySize: CGFloat = 15

    private func scaled(_ size: CGFloat) -> CGFloat { size }
  #endif
}

nonisolated extension BlockTextFont {
  fileprivate func set(isSerif: Bool, isItalic: Bool) -> BlockTextFont {
    guard isSerif || isItalic else { return self }
    var descriptor = fontDescriptor
    if isSerif, let serif = descriptor.withDesign(.serif) { descriptor = serif }
    #if canImport(UIKit)
      if isItalic, let italic = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) { descriptor = italic }
      return BlockTextFont(descriptor: descriptor, size: pointSize)
    #else
      if isItalic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
      return BlockTextFont(descriptor: descriptor, size: pointSize) ?? self
    #endif
  }
}
