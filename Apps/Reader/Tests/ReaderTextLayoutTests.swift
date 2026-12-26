import CoreGraphics
import CryptoKit
import Foundation
import ReaderCore
import ShadowReading
import SwiftUI
import Testing

@testable import Reader

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

@MainActor
@Suite("Reader text layout", TestTimeLimit.standard)
struct ReaderTextLayoutTests {
  private static let markdown = """
    # Arrival

    It rained on the *glass* stair for three days.

    > She kept the letter.

    - A key
    - A coat

    See [the map](https://example.com/map), [a note](mailto:ada@example.com) and [a script](javascript:alert(1)).

    ![The tower](https://example.com/tower.png)

    ```
    let x = 1
    ```
    """

  private func source(_ markdown: String = Self.markdown, title: String = "Arrival") throws -> ChapterSource {
    let document = try MarkdownParser().chapter(markdown)
    let hex = SHA256.hash(data: Data(markdown.utf8)).map { String(format: "%02x", $0) }.joined()
    return ChapterSource(chapter: try #require(ChapterID("c1")), number: 1, title: title, sha256: try #require(ContentDigest(hex)), document: document)
  }

  private func style(_ appearance: ReadingAppearance = ReadingAppearance()) -> ChapterStyle {
    ChapterStyle(appearance: appearance, baseSize: 17, direction: .ltr, language: "en", palette: ReaderPalette.resolve(.paper, scheme: .light, increasedContrast: false))
  }

  @Test("should map every paragraph of the document to its text in order")
  func shouldMapParagraphs() throws {
    let source = try source()

    let rendered = ChapterTextBuilder.build(source, style: style())

    #expect(rendered.spans.paragraphs.map(\.identity) == source.document.paragraphs)
    let string = rendered.text.string as NSString
    #expect(string.substring(with: rendered.spans.paragraphs[0].range) == "Arrival")
    #expect(string.substring(with: rendered.spans.paragraphs[1].range) == "It rained on the glass stair for three days.")
    #expect(string.substring(with: rendered.spans.paragraphs[3].range) == "A key")
    let ranges = rendered.spans.paragraphs.map(\.range)
    #expect(zip(ranges, ranges.dropFirst()).allSatisfy { NSMaxRange($0) <= $1.location })
  }

  @Test("should add the chapter number and title only when the chapter does not open with them")
  func shouldAddTitleOnlyWhenMissing() throws {
    let opened = ChapterTextBuilder.build(try source(), style: style())
    let bare = ChapterTextBuilder.build(try source("It rained.", title: "Arrival"), style: style())

    #expect(opened.text.string.hasPrefix("Arrival"))
    #expect(bare.text.string.hasPrefix("Chapter 1\nArrival\nIt rained."))
  }

  @Test("should link only web and mail addresses")
  func shouldLinkOnlyAllowedSchemes() throws {
    let rendered = ChapterTextBuilder.build(try source(), style: style())
    var links = [URL]()
    rendered.text.enumerateAttribute(.link, in: NSRange(location: 0, length: rendered.text.length)) { value, _, _ in
      if let url = value as? URL { links.append(url) }
    }

    #expect(Set(links.map(\.absoluteString)) == ["https://example.com/map", "mailto:ada@example.com"])
    #expect(rendered.text.string.contains("a script"))
  }

  @Test("should show a remote image as a placeholder with its description and never fetch it")
  func shouldNotFetchRemoteImages() throws {
    let rendered = ChapterTextBuilder.build(try source(), style: style())

    #expect(rendered.text.string.contains("Image not included: The tower"))
    var attachments = 0
    rendered.text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rendered.text.length)) { value, _, _ in
      if value != nil { attachments += 1 }
    }
    #expect(attachments == 0)
  }

  @Test("should return to the same paragraph from the anchor it reports")
  func shouldRoundTripAnchors() throws {
    let rendered = ChapterTextBuilder.build(try source(), style: style())
    let spans = rendered.spans

    for span in spans.paragraphs {
      let middle = span.range.location + span.range.length / 2
      let anchor = spans.anchor(at: middle, reachedEnd: false)

      #expect(anchor.paragraphIndex == span.identity.index)
      #expect(anchor.paragraphHash == span.identity.hash)
      #expect(spans.index(containing: spans.offset(for: anchor)) == span.identity.index)
    }
    #expect(spans.anchor(at: 0, reachedEnd: true).fraction == .end)
    #expect(spans.offset(for: ReadingAnchor(chapter: spans.chapter, fraction: .start, paragraphIndex: 0, paragraphHash: nil)) == 0)
  }

  @Test("should find a search's words inside one paragraph whatever their case or accents")
  func shouldMatchSearchTerms() throws {
    let rendered = ChapterTextBuilder.build(try source(), style: style())
    let string = rendered.text.string

    let matches = rendered.spans.matches(of: "GLÁSS stair", inParagraph: 1, of: string)

    #expect(matches.map { (string as NSString).substring(with: $0) } == ["glass", "stair"])
    #expect(rendered.spans.matches(of: "glass", inParagraph: 0, of: string).isEmpty)
  }

  @Test("should cut a long chapter into contiguous pages that cover all of its text")
  func shouldPaginateContiguously() throws {
    let paragraphs = (1...60).map { "Paragraph \($0) runs on long enough to wrap across a few lines of a narrow page." }.joined(separator: "\n\n")
    let rendered = ChapterTextBuilder.build(try source(paragraphs, title: "Long"), style: style())

    let pages = ChapterPaginator.paginate(rendered.text, pageSize: CGSize(width: 320, height: 480))

    #expect(pages.count > 1)
    #expect(pages.ranges.first?.location == 0)
    #expect(pages.ranges.last.map(NSMaxRange) == rendered.text.length)
    #expect(zip(pages.ranges, pages.ranges.dropFirst()).allSatisfy { NSMaxRange($0) == $1.location })
    let last = try #require(pages.ranges.last)
    #expect(pages.page(containing: last.location + 1) == pages.count - 1)
    #expect(pages.page(containing: 0) == 0)
  }

  @Test("should keep one page for an empty viewport rather than looping")
  func shouldGuardEmptyViewport() throws {
    let rendered = ChapterTextBuilder.build(try source(), style: style())

    let pages = ChapterPaginator.paginate(rendered.text, pageSize: .zero)

    #expect(pages.ranges == [NSRange(location: 0, length: rendered.text.length)])
  }

  @Test("should keep paragraph ranges on whole characters through emoji, CJK, right-to-left text and line breaks")
  func shouldMapUnicodeParagraphs() throws {
    let paragraphs = [
      "Family 👨‍👩‍👧 by the 🌊 sea.",
      "雨の日に、彼女は階段を上った。",
      "قرأت الرسالة مرتين.",
      "First line  \nsecond line.",
    ]
    let markdown = paragraphs.joined(separator: "\n\n")
    let rendered = ChapterTextBuilder.build(try source(markdown, title: "Long"), style: style())
    let string = rendered.text.string as NSString

    let texts = rendered.spans.paragraphs.map { string.substring(with: $0.range) }

    #expect(texts.prefix(3) == ["Family 👨‍👩‍👧 by the 🌊 sea.", "雨の日に、彼女は階段を上った。", "قرأت الرسالة مرتين."])
    #expect(texts[3] == "First line\u{2028}second line.")
    for span in rendered.spans.paragraphs {
      for offset in [span.range.location, span.range.location + span.range.length / 2, NSMaxRange(span.range) - 1] {
        let anchor = rendered.spans.anchor(at: offset, reachedEnd: false)
        #expect(anchor.paragraphIndex == span.identity.index)
        #expect(rendered.spans.index(containing: rendered.spans.offset(for: anchor)) == span.identity.index)
      }
    }
  }

  @Test("should build a chapter once for styles that differ only in theme-free choices, and again for a new theme")
  func shouldNotRebuildForNonLayoutChanges() async throws {
    let cache = RenderCache()
    let source = try source()
    let base = ReadingAppearance()

    _ = await cache.rendered(source, style: style(base))
    _ = await cache.rendered(source, style: style(ReadingAppearance(mode: .paged, tapZones: .off, dimming: 0.4)))
    #expect(cache.builds == 1)

    let black = ChapterStyle(appearance: base, baseSize: 17, direction: .ltr, language: "en", palette: ReaderPalette.resolve(.black, scheme: .light))
    _ = await cache.rendered(source, style: black)
    _ = await cache.rendered(source, style: style(ReadingAppearance(sizeStep: 3)))
    #expect(cache.builds == 3)
  }

  @Test("should stop paginating once cancelled and keep nothing")
  func shouldCancelPagination() async throws {
    let paragraphs = (1...3_000).map { "Paragraph \($0) runs on long enough to wrap across a few lines of a narrow page." }.joined(separator: "\n\n")
    let source = try source(paragraphs, title: "Long")
    let rendered = ChapterTextBuilder.build(source, style: style())
    let key = PageKey(chapter: source.chapter, sha256: source.sha256, style: style(), size: CGSize(width: 200, height: 200))
    let cache = PaginationCache()

    #expect(ChapterPaginator.paginate(rendered.text, pageSize: key.size) { true } == nil)
    let task = Task { await cache.pages(for: rendered, key: key) }
    task.cancel()

    #expect(await task.value == nil)
    #expect(cache.cached(key) == nil)
  }

  @Test("should open every page again from the place it keeps, whatever the page starts with")
  func shouldReopenEveryPage() throws {
    let prose = (1...12).map { "Paragraph \($0) runs on long enough to wrap across a few lines of a narrow page, and then a little further still." }
    let markdown = (0..<20).map { "\(prose[$0 % 12])\n\n---\n\n- A key\n- A coat\n\n1. One\n2. Two[^\($0)]" }.joined(separator: "\n\n")
    let notes = (0..<20).map { "[^\($0)]: The harbor office counts the keeper too, note \($0)." }.joined(separator: "\n")
    let rendered = ChapterTextBuilder.build(try source("\(markdown)\n\n\(notes)", title: "Long"), style: style())

    for height in [180.0, 240, 330] {
      let pages = ChapterPaginator.paginate(rendered.text, pageSize: CGSize(width: 260, height: height))
      #expect(pages.count > 10)
      for (index, range) in pages.ranges.enumerated().dropLast() {
        let anchor = rendered.spans.anchor(ofPage: range, reachedEnd: false)
        #expect(pages.page(containing: rendered.spans.offset(for: anchor)) == index)
      }
      #expect(rendered.spans.anchor(ofPage: try #require(pages.ranges.last), reachedEnd: true).fraction == .end)
    }
  }

  @Test("should find the place between two paragraphs again")
  func shouldRoundTripBetweenParagraphs() throws {
    let rendered = ChapterTextBuilder.build(try source("Before.\n\n---\n\nAfter."), style: style())
    let rule = (rendered.text.string as NSString).range(of: "*  *  *").location

    let anchor = rendered.spans.anchor(at: rule, reachedEnd: false)

    #expect(rendered.spans.offset(for: anchor) == rule)
  }

  @Test("should keep the footnotes' rule on the page of the first footnote")
  func shouldKeepFootnoteRule() throws {
    for count in 1...14 {
      let lead = (1...count).map { "Step \($0)." }.joined(separator: "\n\n")
      let text = ChapterTextBuilder.build(try source("\(lead) Last[^1].\n\n[^1]: The harbor office counts the keeper too."), style: style()).text
      let rule = (text.string as NSString).range(of: "———").location
      let pages = ChapterPaginator.paginate(text, pageSize: CGSize(width: 320, height: 300))
      #expect(pages.page(containing: rule) == pages.page(containing: rule + 4))
    }
  }
}
