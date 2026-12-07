import Foundation
import ReaderCore

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

nonisolated enum TextGeometry {
  private static let probeStep: CGFloat = 4
  private static let probeCount = 24

  static func lineStart(atY y: CGFloat, in manager: NSTextLayoutManager) -> Int? {
    guard let content = manager.textContentManager else { return nil }
    for step in 0..<probeCount {
      let point = CGPoint(x: 0, y: y + CGFloat(step) * probeStep)
      guard let fragment = manager.textLayoutFragment(for: point) else { continue }
      let start = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
      let local = point.y - fragment.layoutFragmentFrame.minY
      let lines = fragment.textLineFragments
      let line = lines.first { $0.typographicBounds.maxY > local } ?? lines.last
      return start + (line?.characterRange.location ?? 0)
    }
    return nil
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

  func offset(of anchor: ReadingAnchor) -> Int? {
    segment(of: anchor.chapter).map { $0.base + $0.spans.offset(for: anchor) }
  }
}

/// Where a continuous view should be: a navigation waits until its chapter is in the text, and a replaced or reflowed text returns to the place last shown.
nonisolated struct ScrollPlacement: Sendable {
  private(set) var appliedNavigation: UUID?
  private(set) var pending: ReadingAnchor?
  private(set) var last: ReadingAnchor?

  mutating func receive(_ navigation: ReaderNavigation?) {
    guard let navigation, navigation.id != appliedNavigation else { return }
    appliedNavigation = navigation.id
    pending = navigation.anchor
  }

  mutating func textReplaced() {
    if pending == nil { pending = last }
  }

  func target(in joined: JoinedChapters) -> (anchor: ReadingAnchor, offset: Int)? {
    guard let pending, let offset = joined.offset(of: pending) else { return nil }
    return (pending, offset)
  }

  mutating func placed(_ anchor: ReadingAnchor) {
    if pending == anchor { pending = nil }
    last = anchor
  }

  mutating func showed(_ anchor: ReadingAnchor?) {
    if let anchor { last = anchor }
  }

  mutating func userScrolled() {
    pending = nil
  }
}
