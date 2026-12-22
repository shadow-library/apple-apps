import CryptoKit
import Foundation
import ReaderCore
import ShadowReading
import SwiftUI
import Testing

@testable import Reader

@MainActor
@Suite("Continuous text placement", TestTimeLimit.quick)
struct ReaderScrollPlacementTests {
  private static func rendered(_ id: String, _ markdown: String) throws -> RenderedChapter {
    let hex = SHA256.hash(data: Data(markdown.utf8)).map { String(format: "%02x", $0) }.joined()
    let source = ChapterSource(
      chapter: try #require(ChapterID(id)), number: 1, title: "", sha256: try #require(ContentDigest(hex)), document: try MarkdownParser().chapter(markdown))
    let style = ChapterStyle(
      appearance: ReadingAppearance(), baseSize: 17, direction: .ltr, language: nil, palette: ReaderPalette.resolve(.paper, scheme: .light, increasedContrast: false))
    return ChapterTextBuilder.build(source, style: style)
  }

  private static func joined(_ chapters: [RenderedChapter]) -> (JoinedChapters, NSAttributedString) {
    var joined = JoinedChapters()
    let text = NSMutableAttributedString()
    for chapter in chapters { text.append(joined.append(chapter)) }
    return (joined, text)
  }

  @Test("should place each chapter after the one before it and a separator")
  func shouldJoinWithSeparator() throws {
    let first = try Self.rendered("c1", "One.\n\nTwo.")
    let second = try Self.rendered("c2", "Three.")
    let (joined, text) = Self.joined([first, second])

    let segment = try #require(joined.segment(of: second.spans.chapter))
    #expect(segment.base == first.text.length + JoinedChapters.separator.utf16.count)
    #expect(text.length == joined.length)
    let three = second.spans.paragraphs[0].range
    #expect((text.string as NSString).substring(with: NSRange(location: segment.base + three.location, length: three.length)) == "Three.")
  }

  @Test("should turn an offset in a later chapter into that chapter's anchor and back")
  func shouldMapAcrossSegments() throws {
    let first = try Self.rendered("c1", "One.\n\nTwo.")
    let second = try Self.rendered("c2", "Three.\n\nFour.")
    let (joined, _) = Self.joined([first, second])
    let base = try #require(joined.segment(of: second.spans.chapter)).base
    let fourth = second.spans.paragraphs[1].range

    let anchor = try #require(joined.anchor(atOffset: base + fourth.location, visibleEnd: base + fourth.location, atDocumentEnd: false))

    #expect(anchor.chapter == second.spans.chapter)
    #expect(anchor.paragraphIndex == 1)
    #expect(joined.offset(of: anchor) == base + fourth.location)
    let separator = base - 1
    #expect(joined.anchor(atOffset: separator, visibleEnd: separator, atDocumentEnd: false)?.chapter == first.spans.chapter)
  }

  @Test("should hold a navigation until its chapter is in the text, then place it once")
  func shouldWaitForChapter() throws {
    let first = try Self.rendered("c1", "One.")
    let third = try Self.rendered("c3", "Five.\n\nSix.")
    var placement = ScrollPlacement()
    let anchor = third.spans.anchor(at: third.spans.paragraphs[1].range.location, reachedEnd: false)

    placement.receive(ReaderNavigation(anchor: anchor))
    #expect(placement.target(in: Self.joined([first]).0) == nil)
    #expect(placement.pending == anchor)

    placement.textReplaced()
    let target = try #require(placement.target(in: Self.joined([third]).0))
    #expect(target.anchor == anchor)
    placement.placed(target.anchor)
    #expect(placement.pending == nil)
    #expect(placement.last == anchor)
  }

  @Test("should return to the place last shown when the text is replaced without a navigation")
  func shouldKeepPlaceOnReplace() throws {
    let chapter = try Self.rendered("c1", "One.\n\nTwo.")
    var placement = ScrollPlacement()
    let shown = chapter.spans.anchor(at: chapter.spans.paragraphs[1].range.location, reachedEnd: false)

    placement.showed(shown)
    placement.textReplaced()

    #expect(placement.target(in: Self.joined([chapter]).0)?.anchor == shown)
  }

  @Test("should apply a navigation once, keep the newest, and drop it when the reader scrolls")
  func shouldPreferNewestAndYieldToReader() throws {
    let chapter = try Self.rendered("c1", "One.\n\nTwo.")
    let older = chapter.spans.anchor(at: 0, reachedEnd: false)
    let newer = chapter.spans.anchor(at: chapter.spans.paragraphs[1].range.location, reachedEnd: false)
    let navigation = ReaderNavigation(anchor: older)
    var placement = ScrollPlacement()

    placement.receive(navigation)
    placement.placed(older)
    placement.receive(navigation)
    #expect(placement.pending == nil)
    placement.receive(ReaderNavigation(anchor: newer))
    #expect(placement.pending == newer)
    placement.userScrolled()
    #expect(placement.pending == nil)
  }
}
