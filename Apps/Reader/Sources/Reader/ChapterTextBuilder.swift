import CoreText
import Foundation
import ReaderCore
import ShadowDesignSystem

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

// Once built, only `ChapterTextBuilder.labelImages` touches the text, on the main actor before any view sees it.
nonisolated struct RenderedChapter: @unchecked Sendable {
  let text: NSAttributedString
  let spans: ParagraphSpans
}

nonisolated enum ReaderLinks {
  static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

  static func url(for target: LinkTarget) -> URL? {
    guard target.isOpenable, let url = target.url, isAllowed(url) else { return nil }
    return url
  }

  static func isAllowed(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), allowedSchemes.contains(scheme) else { return false }
    return scheme == "mailto" || url.host()?.isEmpty == false
  }
}

nonisolated enum ChapterTextBuilder {
  static func build(_ source: ChapterSource, style: ChapterStyle) -> RenderedChapter {
    var builder = Builder(source: source, style: style)
    _ = builder.run { false }
    return builder.finish()
  }

  static func build(_ source: ChapterSource, style: ChapterStyle, isCancelled: () -> Bool) -> RenderedChapter? {
    var builder = Builder(source: source, style: style)
    guard builder.run(isCancelled) else { return nil }
    return builder.finish()
  }

  @MainActor
  static func labelImages(in text: NSAttributedString) {
    #if canImport(UIKit)
      text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
        guard let attachment = value as? FittedImageAttachment else { return }
        attachment.image?.accessibilityLabel = attachment.label
      }
    #endif
  }
}

nonisolated private struct Builder {
  private static let lineSeparator = "\u{2028}"
  private static let languageKey = NSAttributedString.Key(kCTLanguageAttributeName as String)

  let source: ChapterSource
  let style: ChapterStyle
  private var output = NSMutableAttributedString()
  private var spans = [ParagraphSpan]()
  private var nextParagraph = 0

  init(source: ChapterSource, style: ChapterStyle) {
    self.source = source
    self.style = style
  }

  private var size: Double { style.pointSize }
  private var appearance: ReadingAppearance { style.appearance }

  mutating func run(_ isCancelled: () -> Bool) -> Bool {
    if !opensWithTitle { appendTitle() }
    for scene in source.scenes { appendImage(scene, alt: scene.caption ?? "") }
    for block in source.document.blocks {
      if isCancelled() { return false }
      append(block, depth: 0)
    }
    if output.string.hasSuffix("\n") { output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1)) }
    return true
  }

  func finish() -> RenderedChapter {
    RenderedChapter(text: output, spans: ParagraphSpans(chapter: source.chapter, paragraphs: spans, length: output.length))
  }

  private var opensWithTitle: Bool {
    guard case .heading(_, let runs) = source.document.blocks.first else { return false }
    let heading = ParagraphHash.normalizedText(runs.plainText)
    return !heading.isEmpty && heading == ParagraphHash.normalizedText(source.title)
  }

  private mutating func appendTitle() {
    let number = String(localized: "Chapter \(source.number)", table: "Reader")
    let eyebrow = attributes(font: ReaderFonts.font(appearance.typeface, size: size * 0.8), color: style.palette.secondaryText, paragraph: titleStyle(after: 0.3))
    output.append(NSAttributedString(string: number + "\n", attributes: eyebrow))
    let title = source.title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, title != number else { return }
    var heading = attributes(font: ReaderFonts.font(appearance.typeface, size: size * 1.5, bold: true), color: style.palette.text, paragraph: titleStyle(after: 1.6))
    Self.markHeading(&heading, level: 1)
    output.append(NSAttributedString(string: title + "\n", attributes: heading))
  }

  private mutating func append(_ block: Block, depth: Int) {
    switch block {
    case .heading(let level, let runs):
      let scale = [1.4, 1.25, 1.15, 1.05, 1, 1][min(max(level, 1), 6) - 1]
      var base = attributes(font: ReaderFonts.font(appearance.typeface, size: size * scale, bold: true), color: style.palette.text, paragraph: headingStyle(depth: depth))
      Self.markHeading(&base, level: level)
      appendParagraph(runs, base: base, bold: true, italic: false)
    case .paragraph(let runs):
      let color = depth > 0 ? style.palette.secondaryText : style.palette.text
      appendParagraph(runs, base: attributes(font: body(), color: color, paragraph: bodyStyle(depth: depth)), bold: false, italic: false)
    case .blockquote(let inner):
      for block in inner { append(block, depth: depth + 1) }
    case .list(let list):
      appendList(list, depth: depth)
    case .thematicBreak:
      let paragraph = centeredStyle(before: 0.6, after: 1.2)
      output.append(NSAttributedString(string: "*  *  *\n", attributes: attributes(font: body(), color: style.palette.tertiaryText, paragraph: paragraph)))
    case .image(let image):
      appendImageBlock(image)
    case .codeBlock(_, let text):
      let font = ReaderFonts.font(.mono, size: size * 0.85)
      var code = attributes(font: font, color: style.palette.text, paragraph: codeStyle(depth: depth))
      code[.backgroundColor] = PlatformColor(style.palette.well)
      let lines = text.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: Self.lineSeparator)
      output.append(NSAttributedString(string: lines + "\n", attributes: code))
    }
  }

  private mutating func appendParagraph(_ runs: [InlineRun], base: [NSAttributedString.Key: Any], bold: Bool, italic: Bool, prefix: String = "") {
    let start = output.length
    if !prefix.isEmpty { output.append(NSAttributedString(string: prefix, attributes: base)) }
    let textStart = output.length
    for run in runs { output.append(inline(run, base: base, bold: bold, italic: italic, link: nil)) }
    let range = NSRange(location: textStart, length: output.length - textStart)
    output.append(NSAttributedString(string: "\n", attributes: base))
    guard !ParagraphHash.normalizedText(runs.plainText).isEmpty else {
      if range.length == 0, prefix.isEmpty { output.deleteCharacters(in: NSRange(location: start, length: output.length - start)) }
      return
    }
    let paragraphs = source.document.paragraphs
    guard paragraphs.indices.contains(nextParagraph) else { return }
    spans.append(ParagraphSpan(identity: paragraphs[nextParagraph], range: range))
    nextParagraph += 1
  }

  private mutating func appendList(_ list: ListBlock, depth: Int) {
    for (offset, item) in list.items.enumerated() {
      let marker = list.isOrdered ? "\(list.start + offset).\t" : "•\t"
      let base = attributes(font: body(), color: depth > 0 ? style.palette.secondaryText : style.palette.text, paragraph: listStyle(depth: depth))
      appendParagraph(item, base: base, bold: false, italic: false, prefix: marker)
    }
  }

  private func inline(_ run: InlineRun, base: [NSAttributedString.Key: Any], bold: Bool, italic: Bool, link: URL?) -> NSAttributedString {
    switch run {
    case .text(let text):
      return NSAttributedString(string: text, attributes: styled(base, bold: bold, italic: italic, link: link))
    case .lineBreak:
      return NSAttributedString(string: Self.lineSeparator, attributes: styled(base, bold: bold, italic: italic, link: link))
    case .code(let text):
      var attributes = styled(base, bold: bold, italic: false, link: link)
      attributes[.font] = ReaderFonts.font(.mono, size: fontSize(of: base) * 0.9)
      return NSAttributedString(string: text, attributes: attributes)
    case .emphasis(let runs):
      return joined(runs, base: base, bold: bold, italic: true, link: link)
    case .strong(let runs):
      return joined(runs, base: base, bold: true, italic: italic, link: link)
    case .link(let runs, let target):
      return joined(runs, base: base, bold: bold, italic: italic, link: link ?? ReaderLinks.url(for: target))
    }
  }

  private func joined(_ runs: [InlineRun], base: [NSAttributedString.Key: Any], bold: Bool, italic: Bool, link: URL?) -> NSAttributedString {
    let text = NSMutableAttributedString()
    for run in runs { text.append(inline(run, base: base, bold: bold, italic: italic, link: link)) }
    return text
  }

  private func styled(_ base: [NSAttributedString.Key: Any], bold: Bool, italic: Bool, link: URL?) -> [NSAttributedString.Key: Any] {
    var attributes = base
    attributes[.font] = ReaderFonts.font(appearance.typeface, size: fontSize(of: base), bold: bold, italic: italic)
    if let link {
      attributes[.link] = link
      attributes[.foregroundColor] = PlatformColor(style.palette.link)
      attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
    }
    return attributes
  }

  private mutating func appendImageBlock(_ block: ImageBlock) {
    guard case .local(let id) = block.source, let image = source.images[id] else {
      let text = block.alt.isEmpty ? String(localized: "Image not included", table: "Reader") : String(localized: "Image not included: \(block.alt)", table: "Reader")
      let font = ReaderFonts.font(appearance.typeface, size: size * 0.85, italic: true)
      output.append(NSAttributedString(string: text + "\n", attributes: attributes(font: font, color: style.palette.tertiaryText, paragraph: centeredStyle(before: 0.4, after: 1))))
      return
    }
    appendImage(image, alt: block.alt.isEmpty ? image.caption ?? "" : block.alt)
  }

  private mutating func appendImage(_ image: ChapterImage, alt: String) {
    guard let picture = ChapterImages.image(from: image.data) else { return }
    let attachment = FittedImageAttachment(image: picture, label: Self.description(alt))
    let attachmentText = NSMutableAttributedString(attachment: attachment)
    attachmentText.addAttributes(
      attributes(font: body(), color: style.palette.text, paragraph: centeredStyle(before: 0.6, after: alt.isEmpty ? 1.2 : 0.4)),
      range: NSRange(location: 0, length: attachmentText.length))
    output.append(attachmentText)
    output.append(NSAttributedString(string: "\n", attributes: attributes(font: body(), color: style.palette.text, paragraph: centeredStyle(before: 0.6, after: 0.4))))
    let caption = alt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !caption.isEmpty else { return }
    let font = ReaderFonts.font(appearance.typeface, size: size * 0.8, italic: true)
    output.append(
      NSAttributedString(string: caption + "\n", attributes: attributes(font: font, color: style.palette.tertiaryText, paragraph: centeredStyle(before: 0, after: 1.2))))
  }

  private func body() -> PlatformFont {
    ReaderFonts.font(appearance.typeface, size: size)
  }

  private func fontSize(of attributes: [NSAttributedString.Key: Any]) -> Double {
    (attributes[.font] as? PlatformFont).map { Double($0.pointSize) } ?? size
  }

  private func attributes(font: PlatformFont, color: ShadowRGBA, paragraph: NSParagraphStyle) -> [NSAttributedString.Key: Any] {
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: PlatformColor(color), .paragraphStyle: paragraph]
    if let language = style.language { attributes[Self.languageKey] = language }
    return attributes
  }

  private func baseStyle() -> NSMutableParagraphStyle {
    let paragraph = NSMutableParagraphStyle()
    paragraph.baseWritingDirection = style.isRightToLeft ? .rightToLeft : .leftToRight
    paragraph.lineBreakStrategy = []
    paragraph.hyphenationFactor = appearance.hyphenation ? 1 : 0
    paragraph.lineHeightMultiple = appearance.lineHeight
    return paragraph
  }

  private func bodyStyle(depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    let inset = size * 1.25 * Double(depth)
    paragraph.headIndent = inset
    paragraph.firstLineHeadIndent = inset + (appearance.indentsParagraphs ? size * 1.5 : 0)
    paragraph.alignment = appearance.alignment == .justified ? .justified : .natural
    paragraph.paragraphSpacing = size * appearance.paragraphSpacing
    return paragraph
  }

  private func headingStyle(depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    paragraph.headIndent = size * 1.25 * Double(depth)
    paragraph.firstLineHeadIndent = paragraph.headIndent
    paragraph.hyphenationFactor = 0
    paragraph.lineHeightMultiple = 1.2
    paragraph.paragraphSpacingBefore = size * 0.8
    paragraph.paragraphSpacing = size * 0.5
    return paragraph
  }

  private func listStyle(depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    let indent = size * 1.25 * Double(depth)
    paragraph.firstLineHeadIndent = indent + size * 0.4
    paragraph.headIndent = indent + size * 1.8
    paragraph.tabStops = [NSTextTab(textAlignment: .natural, location: paragraph.headIndent)]
    paragraph.defaultTabInterval = size * 1.8
    paragraph.alignment = .natural
    paragraph.paragraphSpacing = size * appearance.paragraphSpacing * 0.5
    return paragraph
  }

  private func codeStyle(depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    paragraph.baseWritingDirection = .leftToRight
    paragraph.hyphenationFactor = 0
    paragraph.lineHeightMultiple = 1.2
    paragraph.headIndent = size * 1.25 * Double(depth)
    paragraph.firstLineHeadIndent = paragraph.headIndent
    paragraph.paragraphSpacing = size * appearance.paragraphSpacing
    return paragraph
  }

  private func titleStyle(after: Double) -> NSParagraphStyle {
    let paragraph = centeredStyle(before: 0, after: after)
    paragraph.lineHeightMultiple = 1.15
    return paragraph
  }

  private func centeredStyle(before: Double, after: Double) -> NSMutableParagraphStyle {
    let paragraph = baseStyle()
    paragraph.alignment = .center
    paragraph.hyphenationFactor = 0
    paragraph.paragraphSpacingBefore = size * before
    paragraph.paragraphSpacing = size * after
    return paragraph
  }

  private static func markHeading(_ attributes: inout [NSAttributedString.Key: Any], level: Int) {
    #if canImport(UIKit)
      attributes[.accessibilityTextHeadingLevel] = level
    #endif
  }

  private static func description(_ alt: String) -> String {
    let label = alt.trimmingCharacters(in: .whitespacesAndNewlines)
    return label.isEmpty ? String(localized: "Illustration", table: "Reader") : label
  }
}

/// Fits an illustration to the line and, on a page, to most of the page's height, so an image never stops pagination.
nonisolated final class FittedImageAttachment: NSTextAttachment {
  static let pageShare: CGFloat = 0.8

  let label: String
  private let natural: CGSize

  init(image: PlatformImage, label: String) {
    natural = image.size
    self.label = label
    super.init(data: nil, ofType: nil)
    self.image = image
    #if os(macOS)
      image.accessibilityDescription = label
    #endif
  }

  required init?(coder: NSCoder) {
    return nil
  }

  var picture: PlatformImage? { image }

  func fitted(width: CGFloat, height: CGFloat?) -> CGRect {
    guard natural.width > 0, natural.height > 0, width > 0 else { return .zero }
    var scale = min(1, width / natural.width)
    if let height, height.isFinite, height > 0, height < 100_000 { scale = min(scale, height * Self.pageShare / natural.height) }
    return CGRect(x: 0, y: 0, width: (natural.width * scale).rounded(.down), height: (natural.height * scale).rounded(.down))
  }

  override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint, characterIndex charIndex: Int)
    -> CGRect
  {
    fitted(width: lineFrag.width - 2 * (textContainer?.lineFragmentPadding ?? 0), height: textContainer?.size.height)
  }

  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect {
    fitted(width: proposedLineFragment.width - 2 * (textContainer?.lineFragmentPadding ?? 0), height: textContainer?.size.height)
  }
}
