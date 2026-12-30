import CoreText
import Foundation
import ReaderCore
import ShadowDesignSystem
import ShadowReading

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

nonisolated extension NSAttributedString.Key {
  static let footnoteReference = NSAttributedString.Key("com.shadow.apps.reader.footnote-reference")
}

/// The note a raised number in the text stands for.
nonisolated final class FootnoteReference: NSObject, Identifiable, Sendable {
  let number: Int
  let text: String

  init?(_ block: Block) {
    guard case .footnote(let footnote) = block else { return nil }
    number = footnote.number
    text = footnote.runs.plainText
  }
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
        guard let attachment = value as? NSTextAttachment, let label = (attachment as? FittedImageAttachment)?.label ?? (attachment as? TableRowAttachment)?.label else { return }
        attachment.accessibilityLabel = label
        attachment.image?.accessibilityLabel = label
      }
    #endif
  }
}

nonisolated private struct Builder {
  private static let drawnRowLimit = 2_000
  private static let lineSeparator = "\u{2028}"
  private static let languageKey = NSAttributedString.Key(kCTLanguageAttributeName as String)

  let source: ChapterSource
  let style: ChapterStyle
  private var output = NSMutableAttributedString()
  private var spans = [ParagraphSpan]()
  private var nextParagraph = 0
  private var hasFootnotes = false
  private let notes: [Int: FootnoteReference]
  private var panel: Panel?

  /// The panel being written. A panel inside another shares its box: a background has one owner per paragraph.
  private struct Panel {
    let box: PanelBox
    let padding: Double
    let color: ShadowRGBA
    let scale: Double
  }

  init(source: ChapterSource, style: ChapterStyle) {
    self.source = source
    self.style = style
    notes = Dictionary(source.document.blocks.compactMap(FootnoteReference.init).map { ($0.number, $0) }) { first, _ in first }
  }

  private var size: Double { style.pointSize }
  private var appearance: ReadingAppearance { style.appearance }

  mutating func run(_ isCancelled: () -> Bool) -> Bool {
    if !opensWithTitle { appendTitle() }
    for scene in source.scenes where !source.placedImages.contains(scene.id) { appendImage(scene, alt: scene.caption ?? "") }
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

  private var textColor: ShadowRGBA { panel?.color ?? style.palette.text }

  private mutating func append(_ block: Block, depth: Int) {
    switch block {
    case .heading(let level, let runs):
      let scale = [1.4, 1.25, 1.15, 1.05, 1, 1][min(max(level, 1), 6) - 1]
      var base = attributes(font: ReaderFonts.font(appearance.typeface, size: size * scale, bold: true), color: style.palette.text, paragraph: headingStyle(depth: depth))
      Self.markHeading(&base, level: level)
      appendParagraph(runs, base: base, bold: true, italic: false)
    case .paragraph(let runs):
      let color = depth > 0 ? style.palette.secondaryText : textColor
      appendParagraph(runs, base: attributes(font: body(), color: color, paragraph: bodyStyle(depth: depth)), bold: false, italic: false)
    case .blockquote(let inner):
      for block in inner { append(block, depth: depth + 1) }
    case .list(let list):
      appendList(list, depth: depth, level: 0)
    case .thematicBreak:
      let paragraph = centeredStyle(before: 0.6, after: 1.2)
      output.append(NSAttributedString(string: "*  *  *\n", attributes: attributes(font: body(), color: style.palette.tertiaryText, paragraph: paragraph)))
    case .image(let image):
      appendImageBlock(image)
    case .codeBlock(_, let text):
      appendBoxed(box(fill: style.palette.well, depth: depth), color: style.palette.text, scale: 1) { builder in
        let font = ReaderFonts.font(.mono, size: builder.size * 0.85)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: Self.lineSeparator)
        builder.output.append(
          NSAttributedString(string: lines + "\n", attributes: builder.attributes(font: font, color: builder.textColor, paragraph: builder.codeStyle(depth: depth))))
      }
    case .table(let table):
      appendTable(table, depth: depth)
    case .panel(let panel):
      appendPanel(panel, depth: depth)
    case .footnote(let footnote):
      appendFootnote(footnote)
    }
  }

  private mutating func appendPanel(_ panel: PanelBlock, depth: Int) {
    let palette = style.palette
    let box: PanelBox
    var color = palette.text
    var scale = 1.0
    switch panel.kind {
    case .system: box = self.box(fill: palette.well, border: palette.link, depth: depth)
    case .chat: box = self.box(fill: palette.well, depth: depth)
    case .letter: box = self.box(fill: palette.well, bar: palette.tertiaryText, depth: depth)
    case .note:
      box = self.box(fill: palette.surface, bar: palette.rule, depth: depth)
      color = palette.secondaryText
      scale = 0.9
    }
    appendBoxed(box, color: color, scale: scale) { builder in
      if let title = panel.title {
        let start = builder.output.length
        let font = ReaderFonts.font(builder.appearance.typeface, size: builder.size * 0.95, bold: true)
        let paragraph = builder.panelTitleStyle(centered: panel.kind == .system, depth: depth)
        var base = builder.attributes(font: font, color: panel.kind == .system ? palette.link : builder.textColor, paragraph: paragraph)
        Self.markHeading(&base, level: 6)
        builder.appendParagraph([.text(title)], base: base, bold: true, italic: false)
        if !panel.blocks.isEmpty { builder.output.addAttribute(.keepsWithNext, value: true, range: NSRange(location: start, length: builder.output.length - start)) }
      }
      for block in panel.blocks { builder.append(block, depth: depth) }
    }
  }

  private func box(fill: ShadowRGBA, border: ShadowRGBA? = nil, bar: ShadowRGBA? = nil, depth: Int) -> PanelBox {
    PanelBox(fill: fill, border: border, bar: bar, inset: size * 1.25 * Double(depth), radius: Radius.lg, isRightToLeft: style.isRightToLeft)
  }

  private mutating func appendBoxed(_ box: PanelBox, color: ShadowRGBA, scale: Double, content: (inout Builder) -> Void) {
    guard panel == nil else { return content(&self) }
    appendSpace(size * 0.8, attributes: [.keepsWithNext: true])
    let start = output.length
    panel = Panel(box: box, padding: size * 0.9, color: color, scale: scale)
    appendSpace(size * 0.7, attributes: [.panelEdge: PanelEdge.top.rawValue, .keepsWithNext: true])
    content(&self)
    trimLastSpacing()
    panel = nil
    appendSpace(size * 0.7, attributes: [.panelEdge: PanelEdge.bottom.rawValue, .staysWithPrevious: true])
    output.addAttribute(.panelBox, value: box, range: NSRange(location: start, length: output.length - start))
    appendSpace(size * 1.1, attributes: [.staysWithPrevious: true])
  }

  private mutating func appendSpace(_ height: Double, attributes extra: [NSAttributedString.Key: Any]) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.minimumLineHeight = height
    paragraph.maximumLineHeight = height
    let base = attributes(font: ReaderFonts.font(appearance.typeface, size: 1), color: style.palette.text, paragraph: paragraph)
    output.append(NSAttributedString(string: "\n", attributes: base.merging(extra) { $1 }))
  }

  private mutating func trimLastSpacing() {
    guard output.length > 0 else { return }
    let last = (output.string as NSString).paragraphRange(for: NSRange(location: output.length - 1, length: 0))
    guard let paragraph = (output.attribute(.paragraphStyle, at: last.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else {
      return
    }
    paragraph.paragraphSpacing = 0
    output.addAttribute(.paragraphStyle, value: paragraph, range: last)
  }

  private mutating func appendTable(_ table: TableBlock, depth: Int) {
    let rows = table.visibleRows
    guard rows.count <= Self.drawnRowLimit else {
      let base = attributes(font: body(), color: textColor, paragraph: bodyStyle(depth: depth))
      for row in rows { appendParagraph([.text(TableBlock.plainText(of: row))], base: base, bold: false, italic: false) }
      return
    }
    let cells = rows.enumerated().map { index, row in
      (0..<table.columnCount).map { column in
        cell(column < row.count ? row[column] : [], alignment: table.alignments[column], isHeader: table.hasHeader && index == 0)
      }
    }
    let columns = TableColumns(
      rows: cells, count: table.columnCount, padding: CGSize(width: size * 0.45, height: size * 0.32), fillsWidth: panel != nil, compactWidth: size * 24)
    let indent = size * 1.25 * Double(depth) + (panel?.padding ?? 0)
    let insets = (leading: CGFloat(indent), trailing: CGFloat(panel?.padding ?? 0))
    if panel == nil { appendSpace(size * 0.3, attributes: [.keepsWithNext: true]) }
    for (index, row) in rows.enumerated() {
      let isHeader = table.hasHeader && index == 0
      let isLast = index == rows.count - 1
      let rule: ShadowRGBA? = isHeader ? style.palette.tertiaryText : isLast ? nil : ruleColor
      let attachment = TableRowAttachment(
        cells: cells[index], stacked: isHeader ? nil : Self.stacked(cells[index], under: table.hasHeader ? cells[0] : []), columns: columns,
        rule: rule, ruleWidth: isHeader ? 1 : 0.5, insets: insets, isRightToLeft: style.isRightToLeft,
        label: isHeader ? row.map(\.plainText).filter { !$0.isEmpty }.joined(separator: ", ") : Self.label(of: row, in: table))
      appendRow(attachment, text: TableBlock.plainText(of: row), indent: indent, keepsWithNext: isHeader && !isLast)
    }
    appendSpace(size * (panel == nil ? 1.1 : 0.5), attributes: [.staysWithPrevious: true])
  }

  /// In a panel the background is already the well colour, so a hairline there takes the text's tertiary colour, fainter.
  private var ruleColor: ShadowRGBA {
    guard panel != nil else { return style.palette.rule }
    let ink = style.palette.tertiaryText
    return ShadowRGBA(red: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha * 0.4)
  }

  /// The lines a screen reader hears, as `label(of:in:)` puts them.
  private static func stacked(_ row: [NSAttributedString], under header: [NSAttributedString]) -> NSAttributedString {
    let text = NSMutableAttributedString()
    for (column, cell) in row.enumerated() where cell.length > 0 {
      let line = NSMutableAttributedString()
      if column > 0, header.indices.contains(column), header[column].length > 0 {
        line.append(header[column])
        line.append(NSAttributedString(string: ": ", attributes: header[column].attributes(at: 0, effectiveRange: nil)))
      }
      line.append(cell)
      if text.length > 0 { text.append(NSAttributedString(string: "\n", attributes: cell.attributes(at: 0, effectiveRange: nil))) }
      text.append(line)
    }
    guard let style = text.length > 0 ? text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle : nil else { return text }
    guard let paragraph = style.mutableCopy() as? NSMutableParagraphStyle else { return text }
    paragraph.alignment = .natural
    text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
    return text
  }

  private static func label(of row: [[InlineRun]], in table: TableBlock) -> String {
    row.enumerated().compactMap { column, cell in
      let value = cell.plainText
      guard !value.isEmpty else { return nil }
      let name = table.header[column].plainText
      return column == 0 || name.isEmpty ? value : "\(name): \(value)"
    }.joined(separator: ", ")
  }

  private mutating func appendRow(_ attachment: TableRowAttachment, text: String, indent: Double, keepsWithNext: Bool) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.baseWritingDirection = style.isRightToLeft ? .rightToLeft : .leftToRight
    paragraph.firstLineHeadIndent = indent
    paragraph.headIndent = indent
    var base = attributes(font: ReaderFonts.font(appearance.typeface, size: 1), color: style.palette.text, paragraph: paragraph)
    if keepsWithNext { base[.keepsWithNext] = true }
    let line = NSMutableAttributedString(attachment: attachment)
    line.append(NSAttributedString(string: "\n"))
    line.addAttributes(base, range: NSRange(location: 0, length: line.length))
    let range = NSRange(location: output.length, length: 1)
    output.append(line)
    if !ParagraphHash.normalizedText(text).isEmpty { recordSpan(range) }
  }

  private func cell(_ runs: [InlineRun], alignment: TableBlock.Alignment, isHeader: Bool) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.baseWritingDirection = style.isRightToLeft ? .rightToLeft : .leftToRight
    paragraph.lineHeightMultiple = 1.1
    switch alignment {
    case .natural: paragraph.alignment = .natural
    case .leading: paragraph.alignment = style.isRightToLeft ? .right : .left
    case .center: paragraph.alignment = .center
    case .trailing: paragraph.alignment = style.isRightToLeft ? .left : .right
    }
    let font = ReaderFonts.font(appearance.typeface, size: size * 0.9 * (panel?.scale ?? 1), bold: isHeader)
    return joined(runs, base: attributes(font: font, color: isHeader ? style.palette.secondaryText : textColor, paragraph: paragraph), bold: isHeader, italic: false, link: nil)
  }

  private mutating func appendFootnote(_ footnote: FootnoteBlock) {
    if !hasFootnotes {
      hasFootnotes = true
      var rule = attributes(font: body(), color: style.palette.rule, paragraph: centeredStyle(before: 0.8, after: 0.6))
      rule[.keepsWithNext] = true
      output.append(NSAttributedString(string: "———\n", attributes: rule))
    }
    let base = attributes(font: ReaderFonts.font(appearance.typeface, size: size * 0.85), color: style.palette.secondaryText, paragraph: listStyle(depth: 0, level: 0))
    appendParagraph(footnote.runs, base: base, bold: false, italic: false, marker: "\(footnote.number).")
  }

  private mutating func appendParagraph(_ runs: [InlineRun], base: [NSAttributedString.Key: Any], bold: Bool, italic: Bool, marker: String = "") {
    let start = output.length
    if !marker.isEmpty { output.append(spaced(marker, attributes: base)) }
    let textStart = output.length
    for run in runs { output.append(inline(run, base: base, bold: bold, italic: italic, link: nil)) }
    let range = NSRange(location: textStart, length: output.length - textStart)
    output.append(NSAttributedString(string: "\n", attributes: base))
    guard !ParagraphHash.normalizedText(runs.plainText).isEmpty else {
      if range.length == 0, marker.isEmpty { output.deleteCharacters(in: NSRange(location: start, length: output.length - start)) }
      return
    }
    recordSpan(range)
  }

  /// Widens the space after a marker up to the text's indent. A tab stop would not do: TextKit 2 shrinks the tab of a line it hyphenates.
  private func spaced(_ marker: String, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
    let text = NSMutableAttributedString(string: marker + "\u{00A0}", attributes: attributes)
    guard let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle else { return text }
    let gap = paragraph.headIndent - paragraph.firstLineHeadIndent - text.size().width
    text.addAttribute(.kern, value: max(gap, -size * 0.1), range: NSRange(location: text.length - 1, length: 1))
    return text
  }

  private mutating func recordSpan(_ range: NSRange) {
    let paragraphs = source.document.paragraphs
    guard paragraphs.indices.contains(nextParagraph) else { return }
    spans.append(ParagraphSpan(identity: paragraphs[nextParagraph], range: range))
    nextParagraph += 1
  }

  private mutating func appendList(_ list: ListBlock, depth: Int, level: Int) {
    for (offset, item) in list.items.enumerated() {
      let marker = list.isOrdered ? "\(list.start + offset)." : level.isMultiple(of: 2) ? "•" : "◦"
      let base = attributes(font: body(), color: depth > 0 ? style.palette.secondaryText : textColor, paragraph: listStyle(depth: depth, level: level))
      if !item.runs.isEmpty { appendParagraph(item.runs, base: base, bold: false, italic: false, marker: marker) }
      for nested in item.lists { appendList(nested, depth: depth, level: level + 1) }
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
    case .strikethrough(let runs):
      let text = NSMutableAttributedString(attributedString: joined(runs, base: base, bold: bold, italic: italic, link: link))
      text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: text.length))
      return text
    case .footnote(let number):
      var attributes = styled(base, bold: false, italic: false, link: nil)
      let fontSize = fontSize(of: base)
      attributes[.font] = ReaderFonts.font(appearance.typeface, size: fontSize * 0.7)
      attributes[.baselineOffset] = fontSize * 0.35
      attributes[.foregroundColor] = PlatformColor(notes[number] == nil ? style.palette.text : style.palette.link)
      attributes[.footnoteReference] = notes[number]
      return NSAttributedString(string: "\(number)", attributes: attributes)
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
    let attachment = FittedImageAttachment(image: picture, data: image.data, label: Self.description(alt))
    let attachmentText = NSMutableAttributedString(attachment: attachment)
    attachmentText.addAttributes(
      attributes(font: body(), color: style.palette.text, paragraph: pictureStyle(after: alt.isEmpty ? 1.2 : 0.4)),
      range: NSRange(location: 0, length: attachmentText.length))
    output.append(attachmentText)
    let caption = alt.trimmingCharacters(in: .whitespacesAndNewlines)
    var ending = attributes(font: body(), color: style.palette.text, paragraph: pictureStyle(after: 0.4))
    if !caption.isEmpty { ending[.keepsWithNext] = true }
    output.append(NSAttributedString(string: "\n", attributes: ending))
    guard !caption.isEmpty else { return }
    let font = ReaderFonts.font(appearance.typeface, size: size * 0.8, italic: true)
    output.append(
      NSAttributedString(string: caption + "\n", attributes: attributes(font: font, color: style.palette.tertiaryText, paragraph: centeredStyle(before: 0, after: 1.2))))
  }

  private func body() -> PlatformFont {
    ReaderFonts.font(appearance.typeface, size: size * (panel?.scale ?? 1))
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
    if let panel { paragraph.tailIndent = -panel.padding }
    return paragraph
  }

  private func indent(depth: Int) -> Double {
    size * 1.25 * Double(depth) + (panel?.padding ?? 0)
  }

  private func panelTitleStyle(centered: Bool, depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    paragraph.alignment = centered ? .center : .natural
    paragraph.hyphenationFactor = 0
    paragraph.lineHeightMultiple = 1.15
    paragraph.headIndent = indent(depth: depth)
    paragraph.firstLineHeadIndent = paragraph.headIndent
    paragraph.paragraphSpacing = size * 0.5
    return paragraph
  }

  /// The line height multiple would stretch the picture's line, leaving a gap above it.
  private func pictureStyle(after: Double) -> NSParagraphStyle {
    let paragraph = centeredStyle(before: 0.6, after: after)
    paragraph.lineHeightMultiple = 1
    return paragraph
  }

  private func bodyStyle(depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    paragraph.headIndent = indent(depth: depth)
    paragraph.firstLineHeadIndent = paragraph.headIndent + (appearance.indentsParagraphs && panel == nil ? size * 1.5 : 0)
    paragraph.alignment = appearance.alignment == .justified && panel == nil ? .justified : .natural
    paragraph.paragraphSpacing = size * (panel == nil ? appearance.paragraphSpacing : 0.6)
    return paragraph
  }

  private func headingStyle(depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    paragraph.headIndent = indent(depth: depth)
    paragraph.firstLineHeadIndent = paragraph.headIndent
    paragraph.hyphenationFactor = 0
    paragraph.lineHeightMultiple = 1.2
    paragraph.paragraphSpacingBefore = size * 0.8
    paragraph.paragraphSpacing = size * 0.5
    return paragraph
  }

  private func listStyle(depth: Int, level: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    let indent = indent(depth: depth) + size * 1.4 * Double(level)
    paragraph.firstLineHeadIndent = indent + size * 0.4
    paragraph.headIndent = indent + size * 1.8
    paragraph.alignment = .natural
    paragraph.paragraphSpacing = size * appearance.paragraphSpacing * 0.5
    return paragraph
  }

  private func codeStyle(depth: Int) -> NSParagraphStyle {
    let paragraph = baseStyle()
    paragraph.baseWritingDirection = .leftToRight
    paragraph.hyphenationFactor = 0
    paragraph.lineHeightMultiple = 1.2
    paragraph.headIndent = indent(depth: depth)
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
    if let panel {
      paragraph.headIndent = panel.padding
      paragraph.firstLineHeadIndent = panel.padding
    }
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
  private let data: Data
  private let natural: CGSize

  init(image: PlatformImage, data: Data, label: String) {
    natural = image.size
    self.data = data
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
  var file: PictureFile { PictureFile(data: data, label: label) }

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
