import Foundation
import ReaderCore

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

nonisolated struct TextLine: Equatable, Sendable {
  let offset: Int
  let y: CGFloat
}

nonisolated enum TextGeometry {
  private static let probeStep: CGFloat = 4
  private static let probeCount = 24

  /// The first line whose text reaches below `y`. A scroll view rounds its offset to pixels, so a line that ends within a point of it is already gone.
  static func line(atY y: CGFloat, in manager: NSTextLayoutManager) -> TextLine? {
    guard let content = manager.textContentManager else { return nil }
    var above: TextLine?
    for step in 0..<probeCount {
      let point = CGPoint(x: 0, y: y + CGFloat(step) * probeStep)
      guard let fragment = manager.textLayoutFragment(for: point) else { continue }
      let start = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
      let top = fragment.layoutFragmentFrame.minY
      let lines = fragment.textLineFragments
      if let line = lines.first(where: { top + $0.typographicBounds.maxY > y + 1 }) {
        return TextLine(offset: start + line.characterRange.location, y: top + line.typographicBounds.minY)
      }
      above = lines.last.map { TextLine(offset: start + $0.characterRange.location, y: top + $0.typographicBounds.minY) } ?? above
    }
    return above
  }

  static func offset(at point: CGPoint, in manager: NSTextLayoutManager) -> Int? {
    guard let content = manager.textContentManager, let fragment = manager.textLayoutFragment(for: point) else { return nil }
    let start = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
    let local = CGPoint(x: point.x - fragment.layoutFragmentFrame.minX, y: point.y - fragment.layoutFragmentFrame.minY)
    let lines = fragment.textLineFragments
    guard let line = lines.first(where: { $0.typographicBounds.maxY > local.y }) ?? lines.last else { return start }
    guard local.x >= line.typographicBounds.minX, local.x <= line.typographicBounds.maxX else { return nil }
    let index = line.characterIndex(for: CGPoint(x: local.x - line.typographicBounds.minX, y: local.y - line.typographicBounds.minY))
    return start + index
  }

  static func bottom(in manager: NSTextLayoutManager) -> CGFloat {
    manager.ensureLayout(for: manager.documentRange)
    return manager.usageBoundsForTextContainer.maxY
  }

  static func y(ofOffset offset: Int, in manager: NSTextLayoutManager) -> CGFloat? {
    guard let content = manager.textContentManager else { return nil }
    let documentStart = content.documentRange.location
    guard let location = content.location(documentStart, offsetBy: max(0, offset)) else { return nil }
    if let range = NSTextRange(location: documentStart, end: content.location(location, offsetBy: 1) ?? location) { manager.ensureLayout(for: range) }
    guard let fragment = manager.textLayoutFragment(for: location) else { return nil }
    let start = content.offset(from: documentStart, to: fragment.rangeInElement.location)
    let local = offset - start
    let lines = fragment.textLineFragments
    let line = lines.last { $0.characterRange.location <= local } ?? lines.first
    return fragment.layoutFragmentFrame.minY + (line?.typographicBounds.minY ?? 0)
  }

  static func link(at offset: Int, in text: NSAttributedString) -> URL? {
    guard offset >= 0, offset < text.length else { return nil }
    let value = text.attribute(.link, at: offset, effectiveRange: nil)
    let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
    return url.flatMap { ReaderLinks.isAllowed($0) ? $0 : nil }
  }

  static func image(at offset: Int, in text: NSAttributedString) -> FittedImageAttachment? {
    guard offset >= 0, offset < text.length else { return nil }
    return text.attribute(.attachment, at: offset, effectiveRange: nil) as? FittedImageAttachment
  }
}

nonisolated extension TextGeometry {
  /// A footnote's number is too small to tap exactly, so the character on either side of it counts too.
  static func footnote(at offset: Int, in text: NSAttributedString) -> FootnoteReference? {
    [offset, offset - 1, offset + 1].lazy.filter { $0 >= 0 && $0 < text.length }
      .compactMap { text.attribute(.footnoteReference, at: $0, effectiveRange: nil) as? FootnoteReference }.first
  }
}

nonisolated struct JoinedChapters {
  static let separator = "\n"

  struct Segment: Sendable {
    let chapter: ChapterID
    let base: Int
    let spans: ParagraphSpans
  }

  private(set) var segments: [Segment] = []
  private(set) var length = 0

  mutating func reset() {
    segments = []
    length = 0
  }

  mutating func append(_ rendered: RenderedChapter) -> NSAttributedString {
    let text = NSMutableAttributedString()
    if !segments.isEmpty, rendered.text.length > 0 {
      text.append(NSAttributedString(string: Self.separator, attributes: rendered.text.attributes(at: 0, effectiveRange: nil)))
    }
    let base = length + text.length
    text.append(segments.isEmpty ? rendered.text : Self.setApart(rendered.text))
    segments.append(Segment(chapter: rendered.spans.chapter, base: base, spans: rendered.spans))
    length += text.length
    return text
  }

  /// Sets a chapter after the first about three lines below the one before it. TextKit takes a paragraph's style from its first character, so the
  /// space goes before the chapter's opening paragraph, not on the separator that ends the previous chapter's last one.
  private static func setApart(_ chapter: NSAttributedString) -> NSAttributedString {
    let text = NSMutableAttributedString(attributedString: chapter)
    let opening = (chapter.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
    let style = chapter.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle ?? NSParagraphStyle()
    guard let paragraph = style.mutableCopy() as? NSMutableParagraphStyle else { return chapter }
    let size = (chapter.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)?.pointSize ?? 17
    paragraph.paragraphSpacingBefore = max(paragraph.paragraphSpacingBefore, size * 3)
    text.addAttribute(.paragraphStyle, value: paragraph, range: opening)
    return text
  }

  func segment(containing offset: Int) -> Segment? {
    segments.last { $0.base <= offset } ?? segments.first
  }

  func segment(of chapter: ChapterID) -> Segment? {
    segments.first { $0.chapter == chapter }
  }

  func anchor(atOffset offset: Int, visibleEnd: Int, atDocumentEnd: Bool) -> ReadingAnchor? {
    guard let segment = segment(containing: offset) else { return nil }
    let end = segment.base + segment.spans.length
    let isLast = segment.chapter == segments.last?.chapter
    let reachedEnd = end <= visibleEnd || (isLast && atDocumentEnd)
    return segment.spans.anchor(at: offset - segment.base, reachedEnd: reachedEnd)
  }

  func spot(of line: TextLine, height: CGFloat) -> ScrollPlacement.Spot? {
    segment(containing: line.offset).map { ScrollPlacement.Spot(chapter: $0.chapter, offset: line.offset - $0.base, length: $0.spans.length, height: height) }
  }

  func offset(of anchor: ReadingAnchor) -> Int? {
    segment(of: anchor.chapter).map { $0.base + $0.spans.offset(for: anchor) }
  }
}

/// Where a continuous view should be: a navigation waits until its chapter is in the text, and a replaced or reflowed text returns to the place last shown,
/// to the same line at the same height while the chapter's text is the same.
nonisolated struct ScrollPlacement: Sendable {
  struct Spot: Equatable, Sendable {
    let chapter: ChapterID
    let offset: Int
    let length: Int
    let height: CGFloat
  }

  struct Target: Equatable, Sendable {
    let anchor: ReadingAnchor
    let offset: Int
    /// Where the line stands in the view, or nil for the reading line at its top.
    let height: CGFloat?
  }

  private(set) var appliedNavigation: UUID?
  private(set) var pending: ReadingAnchor?
  private(set) var last: ReadingAnchor?
  private var spot: Spot?
  private var restores = false

  mutating func receive(_ navigation: ReaderNavigation?) {
    guard let navigation, navigation.id != appliedNavigation else { return }
    appliedNavigation = navigation.id
    pending = navigation.anchor
    restores = false
  }

  /// Called before the text changes, since the change itself can move the view.
  mutating func textReplaced() {
    guard pending == nil else { return }
    pending = last
    restores = true
  }

  func target(in joined: JoinedChapters) -> Target? {
    guard let pending else { return nil }
    if restores, let spot, let segment = joined.segment(of: spot.chapter), segment.spans.length == spot.length {
      return Target(anchor: pending, offset: segment.base + spot.offset, height: spot.height)
    }
    return joined.offset(of: pending).map { Target(anchor: pending, offset: $0, height: nil) }
  }

  mutating func placed(_ anchor: ReadingAnchor) {
    if pending == anchor { pending = nil }
    last = anchor
    spot = nil
  }

  mutating func showed(_ anchor: ReadingAnchor?, at spot: Spot? = nil) {
    guard pending == nil, let anchor else { return }
    last = anchor
    self.spot = spot
  }

  mutating func userScrolled() {
    pending = nil
  }
}
