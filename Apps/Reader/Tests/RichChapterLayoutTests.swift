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
@Suite("Rich chapter layout", TestTimeLimit.standard)
struct RichChapterLayoutTests {
  private static let page = CGSize(width: 320, height: 480)

  private func source(_ markdown: String, images: [String: ChapterImage] = [:], scenes: [ChapterImage] = []) throws -> ChapterSource {
    let hex = SHA256.hash(data: Data(markdown.utf8)).map { String(format: "%02x", $0) }.joined()
    return ChapterSource(
      chapter: try #require(ChapterID("c1")), number: 1, title: "One", sha256: try #require(ContentDigest(hex)),
      document: try MarkdownParser(localImageIDs: Set(images.keys)).chapter(markdown), images: images, scenes: scenes)
  }

  private func rich() throws -> ChapterSource {
    let package = try ReaderUITestRichNovel.package()
    let images = Dictionary(uniqueKeysWithValues: package.images.flatMap { image in [image.file].map { ($0, ChapterImage(id: $0, data: image.data, caption: image.caption)) } })
    return try source(String(decoding: package.chapters[0].markdown, as: UTF8.self), images: images)
  }

  private func build(_ source: ChapterSource, size: ContentSize = .standard) -> RenderedChapter {
    ChapterTextBuilder.build(
      source,
      style: ChapterStyle(
        appearance: ReadingAppearance(), baseSize: size.rawValue, direction: .ltr, language: "en",
        palette: ReaderPalette.resolve(.paper, scheme: .light, increasedContrast: false)))
  }

  private enum ContentSize: CGFloat, CaseIterable {
    case standard = 17
    case accessibility = 53
  }

  private func rows(in text: NSAttributedString) -> [TableRowAttachment] {
    var rows = [TableRowAttachment]()
    text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
      if let row = value as? TableRowAttachment { rows.append(row) }
    }
    return rows
  }

  @Test("should map every paragraph, table row and panel line to its text in order")
  func shouldMapParagraphs() throws {
    let source = try rich()

    let rendered = build(source)

    #expect(rendered.spans.paragraphs.map(\.identity) == source.document.paragraphs)
    let ranges = rendered.spans.paragraphs.map(\.range)
    #expect(ranges.allSatisfy { $0.length > 0 })
    #expect(zip(ranges, ranges.dropFirst()).allSatisfy { NSMaxRange($0) <= $1.location })
  }

  @Test("should read a table row aloud with the headers its cells belong to")
  func shouldLabelRows() throws {
    let rendered = build(try source("| Name | Level |\n|---|--:|\n| Mara | 12 |\n| Teo | **9** |"))

    #expect(rows(in: rendered.text).map(\.label) == ["Name, Level", "Mara, Level: 12", "Teo, Level: 9"])
  }

  @Test("should stack a row under its headers' names once its words no longer fit")
  func shouldStackRows() throws {
    let table = "| Attribute | Value | Change |\n|---|--:|---|\n| Strength | 12 | increased |"
    let standard = rows(in: build(try source(table)).text)
    let large = rows(in: build(try source(table), size: .accessibility).text)

    #expect(standard.map { $0.isStacked(in: Self.page) } == [false, false])
    #expect(large.map { $0.isStacked(in: Self.page) } == [true, true])
    #expect(large[1].stackedText == "Strength\nValue: 12\nChange: increased")
  }

  @Test("should start the text of every item of a list at the same indent", arguments: ContentSize.allCases.map(\.rawValue))
  func shouldAlignListItems(size: CGFloat) throws {
    let text = build(try source("- It remembers every name\n- It never forgets a debt\n\n9. Nine\n10. Ten"), size: try #require(ContentSize(rawValue: size))).text
    let string = text.string as NSString

    for item in ["It remembers", "It never", "Nine", "Ten"] {
      let start = string.range(of: item).location
      let line = string.lineRange(for: NSRange(location: start, length: 0))
      let style = try #require(text.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle)
      let marker = text.attributedSubstring(from: NSRange(location: line.location, length: start - line.location)).size().width
      #expect(abs(style.firstLineHeadIndent + marker - style.headIndent) < 0.5)
    }
  }

  @Test("should carry a footnote's text on its number and find it from beside the number")
  func shouldLinkFootnotes() throws {
    let text = build(try source("It keeps names[^a] well.\n\n[^a]: The keeper too.")).text
    let string = text.string as NSString
    let number = string.range(of: "names").upperBound

    #expect(TextGeometry.footnote(at: number, in: text)?.text == "The keeper too.")
    #expect(TextGeometry.footnote(at: number + 1, in: text)?.number == 1)
    #expect(TextGeometry.footnote(at: 0, in: text) == nil)
    #expect(TextGeometry.footnote(at: string.length, in: text) == nil)
  }

  @Test("should fit every row in the page at any text size", arguments: ContentSize.allCases.map(\.rawValue))
  func shouldFitRows(size: CGFloat) throws {
    let rendered = build(try rich(), size: try #require(ContentSize(rawValue: size)))

    for row in rows(in: rendered.text) {
      let frame = row.fitted(in: Self.page)
      #expect(frame.width > 0 && frame.width <= Self.page.width)
      #expect(frame.height > 0 && frame.height <= Self.page.height)
      #expect(row.picture(size: frame.size) != nil)
    }
  }

  @Test("should page the whole chapter without losing or repeating text", arguments: ContentSize.allCases.map(\.rawValue))
  func shouldPageEverything(size: CGFloat) throws {
    let text = build(try rich(), size: try #require(ContentSize(rawValue: size))).text

    let pages = ChapterPaginator.paginate(text, pageSize: Self.page)

    #expect(pages.ranges.first?.location == 0)
    #expect(pages.ranges.last.map(NSMaxRange) == text.length)
    #expect(zip(pages.ranges, pages.ranges.dropFirst()).allSatisfy { NSMaxRange($0) == $1.location })
    for range in pages.ranges.dropFirst() { #expect(text.attribute(.staysWithPrevious, at: range.location, effectiveRange: nil) == nil) }
  }

  @Test("should never end a page on a table header or a panel title")
  func shouldKeepHeadersWithRows() throws {
    let filler = (1...40).map { "Line \($0) of the climb." }.joined(separator: "\n\n")
    for count in 1...12 {
      let lead = (1...count).map { "Step \($0)." }.joined(separator: "\n\n")
      let text = build(try source("\(lead)\n\n```system Status\nLevel up\n```\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n\(filler)")).text
      for range in ChapterPaginator.paginate(text, pageSize: CGSize(width: 320, height: 300)).ranges.dropLast() {
        #expect(text.attribute(.keepsWithNext, at: NSMaxRange(range) - 1, effectiveRange: nil) == nil)
      }
    }
  }

  @Test("should show a placed scene where the text names it and only an unplaced one at the start")
  func shouldPlaceScenes() throws {
    let data = try #require(try ReaderUITestRichNovel.package().images.last).data
    let placed = ChapterImage(id: "digest-a", data: data, caption: "Placed")
    let loose = ChapterImage(id: "digest-b", data: data + [0], caption: "Loose")
    let rendered = build(try source("Before.\n\n![Placed](images/a.png)\n\nAfter.", images: ["images/a.png": placed], scenes: [placed, loose]))
    let string = rendered.text.string as NSString

    #expect(string.range(of: "Loose").location < string.range(of: "Before.").location)
    #expect(string.range(of: "Placed").location > string.range(of: "Before.").location)
    #expect(string.components(separatedBy: "Placed").count == 2)
  }

  @Test("should keep two panels in a row in two boxes")
  func shouldSeparatePanels() throws {
    let text = build(try source("```system A\none\n```\n\n```system B\ntwo\n```")).text
    var boxes = [ObjectIdentifier]()
    text.enumerateAttribute(.panelBox, in: NSRange(location: 0, length: text.length)) { value, _, _ in
      if let box = value as? PanelBox, boxes.last != ObjectIdentifier(box) { boxes.append(ObjectIdentifier(box)) }
    }
    #expect(Set(boxes).count == 2)
  }

  @Test("should lay each panel of a continuous chapter out as one box with both its ends")
  func shouldJoinPanels() throws {
    let storage = NSTextContentStorage()
    let manager = NSTextLayoutManager()
    let container = NSTextContainer(size: CGSize(width: 360, height: 0))
    let viewport = Viewport(bounds: CGRect(x: 0, y: 0, width: 360, height: 10_000))
    container.lineFragmentPadding = 0
    manager.textContainer = container
    manager.textViewportLayoutController.delegate = viewport
    storage.addTextLayoutManager(manager)
    storage.attributedString = build(try rich()).text
    manager.textViewportLayoutController.layoutViewport()

    let stretches = PanelStretch.laidOut(in: manager)

    #expect(stretches.count == 4)
    #expect(Set(stretches.map { ObjectIdentifier($0.box) }).count == 4)
    for stretch in stretches { #expect(stretch.hasTop && stretch.hasBottom && stretch.frame.width == 360 && stretch.frame.height > 40) }
    #expect(zip(stretches, stretches.dropFirst()).allSatisfy { $0.frame.maxY < $1.frame.minY })
  }

  private final class Viewport: NSObject, NSTextViewportLayoutControllerDelegate {
    private let bounds: CGRect

    init(bounds: CGRect) {
      self.bounds = bounds
    }

    func viewportBounds(for controller: NSTextViewportLayoutController) -> CGRect { bounds }

    func textViewportLayoutController(_ controller: NSTextViewportLayoutController, configureRenderingSurfaceFor fragment: NSTextLayoutFragment) {}
  }
}
