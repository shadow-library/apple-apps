import Foundation
import Testing

@testable import ShadowReading

@Suite("Markdown parser", TestTimeLimit.quick)
struct MarkdownParserTests {
  private func parse(_ markdown: String, images: Set<String> = []) throws -> [Block] {
    try MarkdownParser(localImageIDs: images).parse(markdown)
  }

  private func runs(of block: Block) throws -> [InlineRun] {
    guard case .paragraph(let runs) = block else { throw ExpectationFailed() }
    return runs
  }

  @Test func shouldParseParagraphsSeparatedByBlankLines() throws {
    #expect(try parse("One.\n\nTwo\nlines.") == [.paragraph([.text("One.")]), .paragraph([.text("Two lines.")])])
  }

  @Test func shouldTreatCRLFAndLoneCRAsNewlines() throws {
    #expect(try parse("One.\r\n\r\nTwo.\r\rThree.") == [.paragraph([.text("One.")]), .paragraph([.text("Two.")]), .paragraph([.text("Three.")])])
  }

  @Test func shouldStripByteOrderMark() throws {
    #expect(try parse("\u{FEFF}Hello") == [.paragraph([.text("Hello")])])
  }

  @Test(arguments: ["***", "---", "* * *", "- - -", "___", "  ***  ", "*****"])
  func shouldReadSceneBreaks(marker: String) throws {
    #expect(try parse("Before.\n\n\(marker)\n\nAfter.") == [.paragraph([.text("Before.")]), .thematicBreak, .paragraph([.text("After.")])])
  }

  @Test func shouldEndAParagraphAtASceneBreakWithoutBlankLines() throws {
    #expect(try parse("Before.\n***\nAfter.") == [.paragraph([.text("Before.")]), .thematicBreak, .paragraph([.text("After.")])])
  }

  @Test func shouldNotTreatTwoMarkersAsASceneBreak() throws {
    #expect(try parse("**") == [.paragraph([.text("**")])])
  }

  @Test func shouldReadHeadingsWithClosingHashes() throws {
    #expect(
      try parse("# One\n\n### Three ###\n\n####### Seven") == [
        .heading(level: 1, runs: [.text("One")]), .heading(level: 3, runs: [.text("Three")]), .paragraph([.text("####### Seven")]),
      ])
  }

  @Test func shouldNotReadAHashWithoutASpaceAsAHeading() throws {
    #expect(try parse("#hashtag") == [.paragraph([.text("#hashtag")])])
  }

  @Test func shouldReadBlockquotesWithParagraphs() throws {
    #expect(try parse("> A\n>\n> B") == [.blockquote([.paragraph([.text("A")]), .paragraph([.text("B")])])])
  }

  @Test func shouldBoundBlockquoteNesting() throws {
    let deep = String(repeating: "> ", count: 200) + "deep"
    let document = try MarkdownParser().parse(deep)
    #expect(document.flatMap(\.paragraphTexts).count == 1)
  }

  @Test func shouldReadBulletAndOrderedLists() throws {
    let blocks = try parse("- a\n- b\n  more\n\n3. c\n4. d")
    #expect(
      blocks == [
        .list(ListBlock(isOrdered: false, items: [ListItem([.text("a")]), ListItem([.text("b more")])])),
        .list(ListBlock(isOrdered: true, start: 3, items: [ListItem([.text("c")]), ListItem([.text("d")])])),
      ])
  }

  @Test func shouldNotStartAListFromAYearInsideAParagraph() throws {
    #expect(try parse("It was\n1990. Then more.") == [.paragraph([.text("It was 1990. Then more.")])])
  }

  @Test func shouldReadFencedCodeAndAcceptAnUnterminatedFence() throws {
    #expect(try parse("```swift\nlet a = 1\n```\n\nAfter") == [.codeBlock(language: "swift", text: "let a = 1"), .paragraph([.text("After")])])
    #expect(try parse("```\nopen\n\nstill code") == [.codeBlock(language: nil, text: "open\n\nstill code")])
  }

  @Test func shouldReturnAnEmptyDocumentForEmptyAndBlankChapters() throws {
    #expect(try MarkdownParser().parse("") == [])
    #expect(try MarkdownParser().parse("\n \n\t\n\u{3000}\n") == [])
  }

  @Test func shouldReadEmphasisStrongAndNesting() throws {
    #expect(
      try parse("*a* **b** ***c*** **a *b* c**") == [
        .paragraph([
          .emphasis([.text("a")]), .text(" "), .strong([.text("b")]), .text(" "), .emphasis([.strong([.text("c")])]), .text(" "),
          .strong([.text("a "), .emphasis([.text("b")]), .text(" c")]),
        ])
      ])
  }

  @Test func shouldKeepUnterminatedMarkersAsText() throws {
    #expect(try parse("*open and **also open") == [.paragraph([.text("*open and **also open")])])
    #expect(try parse("2 * 3 * 4") == [.paragraph([.text("2 * 3 * 4")])])
    #expect(try parse("snake_case_name") == [.paragraph([.text("snake_case_name")])])
  }

  @Test func shouldHandleCrossingMarkersWithoutLosingText() throws {
    let block = try #require(try parse("*a **b* c**").first)
    let content = try runs(of: block)
    #expect(content.plainText.replacingOccurrences(of: "*", with: "") == "a b c")
  }

  @Test func shouldReadCodeSpansAndLeaveUnmatchedBackticksLiteral() throws {
    #expect(try parse("use `a*b*` and ``x ` y``") == [.paragraph([.text("use "), .code("a*b*"), .text(" and "), .code("x ` y")])])
    #expect(try parse("tick ` alone") == [.paragraph([.text("tick ` alone")])])
  }

  @Test func shouldBreakOnAnOddNumberOfTrailingBackslashesOnly() throws {
    #expect(try parse("a\\\\\nb") == [.paragraph([.text("a\\ b")])])
    #expect(try parse("a\\\\\\\nb") == [.paragraph([.text("a\\"), .lineBreak, .text("b")])])
  }

  @Test func shouldReadEscapes() throws {
    #expect(try parse(#"\*not\* emphasis \q"#) == [.paragraph([.text(#"*not* emphasis \q"#)])])
  }

  @Test func shouldReadHardBreaksFromTrailingSpacesAndBackslash() throws {
    #expect(try parse("a  \nb\\\nc") == [.paragraph([.text("a"), .lineBreak, .text("b"), .lineBreak, .text("c")])])
  }

  @Test func shouldJoinSoftBreaksBetweenCJKWithoutASpace() throws {
    #expect(try parse("你好\n世界\nand more") == [.paragraph([.text("你好世界 and more")])])
  }

  @Test func shouldKeepCJKTextIntact() throws {
    #expect(
      try parse("# 第一章\n\n「你好，」他说。**重要**的事。") == [
        .heading(level: 1, runs: [.text("第一章")]),
        .paragraph([.text("「你好，」他说。"), .strong([.text("重要")]), .text("的事。")]),
      ])
  }

  @Test func shouldRenderHTMLAsLiteralText() throws {
    #expect(try parse("<script>alert(1)</script> <b>bold</b>") == [.paragraph([.text("<script>alert(1)</script> <b>bold</b>")])])
    #expect(try parse("<img src=x onerror=alert(1)>") == [.paragraph([.text("<img src=x onerror=alert(1)>")])])
  }

  @Test func shouldClassifyLinks() throws {
    let blocks = try parse("[web](https://example.com/a) [mail](mailto:a@b.c) [js](javascript:alert(1)) [file](file:///etc/passwd) [rel](chapter-2) [d](data:text/html,x)")
    let block = try #require(blocks.first)
    let targets = try runs(of: block).compactMap { run -> LinkTarget? in
      guard case .link(_, let target) = run else { return nil }
      return target
    }
    #expect(targets.map(\.kind) == [.web, .mail, .refused(scheme: "javascript"), .refused(scheme: "file"), .refused(scheme: ""), .refused(scheme: "data")])
    #expect(targets.map(\.requiresConfirmation) == [true, true, false, false, false, false])
    #expect(targets.map(\.isRemote) == [true, false, false, false, false, false])
    #expect(targets.map { $0.url == nil } == [false, false, true, true, true, true])
  }

  @Test func shouldKeepNestedEmphasisInsideLinkLabels() throws {
    let blocks = try parse("[**bold** label](https://example.com)")
    #expect(blocks == [.paragraph([.link([.strong([.text("bold")]), .text(" label")], LinkTarget(destination: "https://example.com", kind: .web))])])
  }

  @Test func shouldLinkAWebAddressInAngleBracketsAndLeaveOtherBracketsAsText() throws {
    let blocks = try MarkdownParser().parse("See <https://example.com/a>. <script>x</script> <javascript:x>")
    let link = InlineRun.link([.text("https://example.com/a")], LinkTarget(destination: "https://example.com/a", kind: .web))
    #expect(blocks == [.paragraph([.text("See "), link, .text(". <script>x</script> <javascript:x>")])])
  }

  @Test func shouldDropLinkTitles() throws {
    let block = try #require(try parse(#"[a](https://example.com "title")"#).first)
    let first = try #require(try runs(of: block).first)
    let target = try #require(first.linkTarget)
    #expect(target.destination == "https://example.com")
  }

  @Test func shouldResolveOnlySuppliedLocalImages() throws {
    let blocks = try parse(
      "![Map](map-1)\n\n![Path](images/map-2.png)\n\n![Remote](https://example.com/a.png)\n\n![Protocol](//example.com/a.png)\n\n![Gone](unknown)", images: ["map-1", "map-2"])
    #expect(
      blocks == [
        .image(ImageBlock(source: .local(id: "map-1"), alt: "Map")), .image(ImageBlock(source: .local(id: "map-2"), alt: "Path")),
        .image(ImageBlock(source: .remote("https://example.com/a.png"), alt: "Remote")), .image(ImageBlock(source: .remote("//example.com/a.png"), alt: "Protocol")),
        .image(ImageBlock(source: .missing("unknown"), alt: "Gone")),
      ])
    #expect(ImageSource.remote("x").isRemote && !ImageSource.local(id: "x").isRemote)
  }

  @Test func shouldNeverResolveARemoteReferenceToALocalImage() throws {
    let blocks = try parse("![A](https://evil.example/x/a.png)\n\n![B](//evil.example/b)\n\n![C](a)", images: ["a", "b"])
    #expect(
      blocks == [
        .image(ImageBlock(source: .remote("https://evil.example/x/a.png"), alt: "A")), .image(ImageBlock(source: .remote("//evil.example/b"), alt: "B")),
        .image(ImageBlock(source: .local(id: "a"), alt: "C")),
      ])
  }

  @Test func shouldTurnInlineImagesIntoTheirAltText() throws {
    #expect(try parse("See ![the map](https://example.com/m.png) here") == [.paragraph([.text("See the map here")])])
  }

  @Test func shouldRefuseChaptersOverTheByteLimit() {
    let parser = MarkdownParser(byteLimit: 10)
    #expect(throws: MarkdownError.tooLarge(bytes: 11, limit: 10)) { try parser.parse("12345678901") }
    #expect(throws: MarkdownError.tooLarge(bytes: 11, limit: 10)) { try parser.parse(data: Data("12345678901".utf8)) }
  }

  @Test func shouldRefuseInvalidUTF8Data() {
    #expect(throws: MarkdownError.notUTF8) { try MarkdownParser().parse(data: Data([0xFF, 0xFE, 0x41])) }
  }

  @Test func shouldAcceptAChapterAtTheDefaultLimit() throws {
    let text = String(repeating: "a", count: MarkdownParser.defaultByteLimit)
    #expect(try MarkdownParser().parse(text).flatMap(\.paragraphTexts).count == 1)
  }

  @Test func shouldParseAVeryLongParagraph() throws {
    let text = String(repeating: "word ", count: 200_000)
    let document = try MarkdownParser().parse(text)
    #expect(document.flatMap(\.paragraphTexts).count == 1)
  }
}

@Suite("Markdown parser adversarial input", TestTimeLimit.standard)
struct MarkdownParserAdversarialTests {
  private func parse(_ markdown: String) throws -> [Block] {
    try MarkdownParser().parse(markdown)
  }

  private func preservesText(_ source: String) throws {
    let document = try parse(source)
    #expect(document.flatMap(\.paragraphTexts).count <= 1)
    #expect(flatten(document).filter { $0 == "a" || $0 == "b" } == source.filter { $0 == "a" || $0 == "b" })
  }

  @Test func shouldSurviveManyUnclosedEmphasisOpeners() throws {
    try preservesText(String(repeating: "*a ", count: 300_000))
    try preservesText(String(repeating: "_a ", count: 300_000))
  }

  @Test func shouldSurviveAlternatingMarkers() throws {
    try preservesText(String(repeating: "*_", count: 400_000))
    try preservesText(String(repeating: "*a_b", count: 200_000))
  }

  @Test func shouldSurviveManyUnclosedBackticks() throws {
    try preservesText(String(repeating: "`a``b```", count: 100_000))
  }

  @Test func shouldSurviveHundredThousandLevelsOfNestedImagesAndLinks() throws {
    let levels = 100_000
    let images = String(repeating: "![", count: levels) + "a" + String(repeating: "](u)", count: levels)
    let links = String(repeating: "[", count: levels) + "a" + String(repeating: "](u)", count: levels)
    #expect(try parse(images).flatMap(\.paragraphTexts).count <= 1)
    #expect(try parse(links).flatMap(\.paragraphTexts).count <= 1)
  }

  @Test func shouldParseUnmatchedEmphasisClosersInLinearTime() throws {
    let document = try parse(String(repeating: "a* ", count: 300_000))
    #expect(document.flatMap(\.paragraphTexts).count == 1)
    let crossing = try parse(String(repeating: "*a _b* ", count: 100_000))
    #expect(crossing.flatMap(\.paragraphTexts).count == 1)
  }

  @Test func shouldSurviveUnterminatedLinkDestinationsAndTitles() throws {
    try preservesText(String(repeating: "[a](<", count: 400_000))
    try preservesText(String(repeating: "[a](x (", count: 250_000))
    try preservesText(String(repeating: "[a](x \"", count: 250_000))
  }

  @Test func shouldSurviveManyUnclosedBrackets() throws {
    try preservesText(String(repeating: "[a", count: 400_000))
    try preservesText(String(repeating: "[](", count: 300_000))
    try preservesText(String(repeating: "![", count: 400_000))
  }

  @Test func shouldSurviveDeepQuoteAndListNesting() throws {
    _ = try parse(String(repeating: ">", count: 100_000) + " x")
    _ = try parse((0..<20_000).map { String(repeating: " ", count: $0 % 50) + "- item" }.joined(separator: "\n"))
  }

  @Test func shouldSurviveManyHeadingsAndBreaks() throws {
    let document = try parse(String(repeating: "# h\n***\n", count: 50_000))
    #expect(document.flatMap(\.paragraphTexts).count == 50_000)
  }

  @Test func shouldKeepEveryCharacterOfPlainTextAcrossRandomMarkerSoup() throws {
    var generator = SeededGenerator(seed: 7)
    let alphabet = Array("ab *_`[]!\\#>-\n1.<~ 你")
    for _ in 0..<300 {
      let source = String((0..<200).map { _ in alphabet[Int(generator.next() % UInt64(alphabet.count))] })
      let document = try parse(source)
      let letters = source.filter { $0 == "a" || $0 == "b" || $0 == "你" }
      let rendered = flatten(document).filter { $0 == "a" || $0 == "b" || $0 == "你" }
      #expect(rendered == letters, "changed text from \(source.debugDescription)")
    }
  }

  private func flatten(_ blocks: [Block]) -> String {
    blocks.map { block -> String in
      switch block {
      case .heading(_, let runs), .paragraph(let runs): runs.plainText
      case .blockquote(let inner): flatten(inner)
      case .list(let list): list.paragraphTexts.joined()
      case .image(let image): image.alt
      case .codeBlock(let language, let text): (language ?? "") + text
      case .thematicBreak: ""
      case .table, .panel, .footnote: block.paragraphTexts.joined()
      }
    }.joined()
  }
}

struct SeededGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

  mutating func next() -> UInt64 {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return state >> 33
  }
}

struct ExpectationFailed: Error {}

extension InlineRun {
  var linkTarget: LinkTarget? {
    guard case .link(_, let target) = self else { return nil }
    return target
  }
}
