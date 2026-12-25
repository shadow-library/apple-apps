import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Pasteboard", TestTimeLimit.quick)
struct PasteboardTests {
  private func read(_ items: PasteboardItems, plain: Bool = false) throws -> PasteboardContent? {
    var options = PasteboardReader.Options()
    options.isPlain = plain
    options.resolver = MarkupWorld.resolver
    return try PasteboardReader.read(items, options: options)
  }

  private func check(_ items: PasteboardItems, _ source: PasteboardContent.Source, _ wanted: String, _ location: SourceLocation = #_sourceLocation) throws {
    let content = try #require(try read(items), sourceLocation: location)
    #expect(content.source == source, sourceLocation: location)
    expect(outline(content.branches), is: wanted, location)
  }

  @Test func shouldPreferItsOwnBlocks() throws {
    let branches = SamplePage.branches
    let items = PasteboardItems(blocks: BlockClipboard.data(branches), html: Data("<p>html</p>".utf8), text: "text")
    #expect(try read(items)?.branches == branches)
    #expect(try read(items)?.source == .blocks)
    try check(PasteboardItems(blocks: Data("{}".utf8), html: Data("<p><b>html</b></p>".utf8), text: "text"), .html, "paragraph {b:html}")
  }

  @Test func shouldReadTheStylesOfOtherPrograms() throws {
    try check(PasteboardItems(html: Data("<p>a <b>b</b></p><ul><li>c</li></ul>".utf8), text: "a b\nc"), .html, "paragraph a {b:b}\nbulleted c")
    try check(PasteboardItems(html: Data("<meta charset=utf-8>".utf8), text: "words"), .text, "paragraph words")
  }

  @Test func shouldSeeMarkdownInHTMLThatSaysNothing() throws {
    let html = Data("<div>## Head</div><div>**bold** words</div>".utf8)
    try check(PasteboardItems(html: html, text: "## Head\n**bold** words"), .markdown, "heading_2 Head\nparagraph {b:bold} words")
    try check(PasteboardItems(html: Data("<h2>**Head**</h2>".utf8), text: "**Head**"), .html, "heading_2 **Head**")
  }

  @Test func shouldTakeWhatAnEditorCopiesForCode() throws {
    let html = Data(
      "<meta charset='utf-8'><div style=\"color: #cccccc;background-color: #1f1f1f;font-family: Menlo, Monaco, 'Courier New', monospace;white-space: pre;\"><div><span style=\"color: #569cd6;\">let</span> a</div></div>"
        .utf8)
    try check(PasteboardItems(html: html, text: "let a = 1\n  let b = 2\n"), .html, "code let a = 1⏎  let b = 2")
    try check(PasteboardItems(html: html, text: "let a"), .text, "paragraph let a")
    try check(PasteboardItems(html: html, text: "# Head\n\n- a\n- b `c`"), .markdown, "heading_1 Head\nbulleted a\nbulleted b {c:c}")
  }

  @Test(arguments: [
    "# Head\n\ntext", "text\n\n## Head", "```\ncode\n```", "| a | b |\n|---|---|\n| 1 | 2 |", "see [this](https://a.example) page", "some **bold** words", "> quote\n\n- list",
    "- a `b`", "1. *a*\n2. b",
  ])
  func shouldKnowMarkdown(_ text: String) { #expect(PasteboardReader.looksLikeMarkdown(text)) }

  @Test(arguments: [
    "", "words", "# remark\nname = value", "#!/bin/sh\necho", "- a\n- b", "2 ** 3 ** 4", "def f(*args, **kwargs):\n  return **kwargs", "a * b * c", "snake_case_name and _other",
    "array[1](2)", "> only a quote", "#hashtag #two", "/** note **/", "5 | 6\n7 - 8", "a - b",
  ])
  func shouldNotTakeOtherTextForMarkdown(_ text: String) { #expect(!PasteboardReader.looksLikeMarkdown(text)) }

  @Test func shouldKeepTheHeadOfPastedMarkdown() throws {
    try check(PasteboardItems(markdown: "---\na: b\n---\n\n*x*"), .markdown, "divider\nheading_2 a: b\nparagraph {i:x}")
    try check(PasteboardItems(markdown: "a\nb"), .markdown, "paragraph a⏎b")
  }

  @Test func shouldReadTheCellsOfASpreadsheet() throws {
    let content = try #require(try read(PasteboardItems(text: "Name\tSum\r\nAda\t\"3\n6\"\r\n")))
    #expect(content.source == .grid)
    #expect(content.grid?.map { $0.map(\.plain) } == [["Name", "Sum"], ["Ada", "3\n6"]])
    expect(outline(content.branches), is: "table\n  table_row Name | Sum\n  table_row Ada | 3⏎6")
    let html = try #require(try read(PasteboardItems(html: Data("<table><tr><td>a</td><td><b>b</b></td></tr><tr><td></td><td>d</td></tr></table>".utf8), text: "a\tb\n\td")))
    #expect(html.source == .html)
    #expect(html.grid == [["a", SamplePage.text("b", .bold)], ["", "d"]])
  }

  @Test func shouldNotTakeIndentedLinesForCells() throws {
    try check(PasteboardItems(text: "\tif a\n\t\tb"), .text, "paragraph \tif a\nparagraph \t\tb".replacing("\t\tb", with: "\t\tb"))
    try check(PasteboardItems(text: "\t•\tone\n\t•\ttwo"), .text, "bulleted one\nbulleted two")
    #expect(try read(PasteboardItems(text: "a\tb\nc"))?.grid == nil)
  }

  @Test func shouldOfferALinkForTheSelectedWords() throws {
    let plain = try #require(try read(PasteboardItems(text: " https://a.example/x?y=1 \n")))
    #expect(plain.source == .link && plain.link == "https://a.example/x?y=1")
    expect(outline(plain.branches), is: "paragraph {→https://a.example/x?y=1:https://a.example/x?y=1}")
    let named = try #require(try read(PasteboardItems(text: "https://a.example", url: "https://a.example", urlTitle: "A page")))
    expect(outline(named.branches), is: "paragraph {→https://a.example:A page}")
    #expect(try read(PasteboardItems(html: Data("<a href='https://a.example'>A <b>page</b></a>".utf8), text: "A page"))?.link == "https://a.example")
    #expect(try read(PasteboardItems(text: "see https://a.example"))?.link == nil)
    #expect(try read(PasteboardItems(text: "file:///etc/passwd"))?.link == nil)
    #expect(try read(PasteboardItems(text: "javascript:alert(1)"))?.link == nil)
  }

  @Test func shouldPasteWithoutStyleWhenAsked() throws {
    let items = PasteboardItems(blocks: BlockClipboard.data(SamplePage.branches), html: Data("<b>a</b>".utf8), text: "**a**\n- b\n\nhttps://a.example")
    let content = try #require(try read(items, plain: true))
    expect(outline(content.branches), is: "paragraph **a**\nparagraph - b\nparagraph https://a.example")
    #expect(try read(PasteboardItems(text: "a\tb"), plain: true)?.grid == [["a", "b"]])
  }

  @Test func shouldSayNothingForNothing() throws {
    #expect(try read(PasteboardItems()) == nil)
    #expect(try read(PasteboardItems(html: Data(), markdown: "", text: " \n", url: "")) == nil)
  }

  @Test func shouldFallBackAndOnlyThenFail() throws {
    var options = PasteboardReader.Options()
    options.limits = MarkupLimits(bytes: 20)
    let long = Data("<p>a long piece of HTML</p>".utf8)
    #expect(try PasteboardReader.read(PasteboardItems(html: long, text: "short"), options: options)?.source == .text)
    #expect { try PasteboardReader.read(PasteboardItems(html: long, text: String(repeating: "x", count: 21)), options: options) } throws: {
      ($0 as? FolioError)?.reason == .markupTooLarge
    }
  }
}

@Suite("Block clipboard", TestTimeLimit.quick)
struct BlockClipboardTests {
  @Test func shouldKeepEverythingABlockHas() throws {
    try forAll(iterations: 200) { generator in
      var trees = RandomTrees(generator, .html)
      let branches = trees.branches()
      let data = BlockClipboard.data(branches)
      let read = try BlockClipboard.branches(in: data)
      #expect(read == branches)
    }
    let unknown = Block(
      id: .new(), type: StoredChoice(rawValue: "hologram"), text: "Words", attributes: BlockAttributes(stored: .object(["depth": .int(3)])) ?? BlockAttributes(), isChecked: true)
    #expect(try BlockClipboard.branches(in: BlockClipboard.data([BlockBranch(unknown)])) == [BlockBranch(unknown)])
  }

  @Test func shouldKeepTreesAsDeepAsTheyGo() throws {
    var branch = BlockBranch(Block(.bulleted, "end"))
    for _ in 0..<FlatBranches.deepest { branch = BlockBranch(Block(.bulleted, "x"), [branch]) }
    #expect(try BlockClipboard.branches(in: BlockClipboard.data([branch])) == [branch])
  }

  @Test func shouldNotNestWithoutEnd() throws {
    var list = FlatBranches()
    list.entries = (0..<50_000).map { FlatBranches.Entry(depth: $0, block: Block(.bulleted, "x")) }
    let read = FlatBranches(list.branches).entries
    #expect(read.map(\.block) == list.entries.map(\.block))
    #expect(read.map(\.depth).max() == FlatBranches.deepest)
  }

  @Test func shouldCopyAPartOfAText() throws {
    let words = SamplePage.text("a ", .bold) + SamplePage.text("b", [], .page(MarkupWorld.page))
    let branches = try BlockClipboard.branches(in: BlockClipboard.data(words))
    #expect(branches.map(\.block.text) == [words])
    #expect(branches.map(\.block.type) == [.known(.paragraph)])
  }

  @Test(arguments: [
    "", "{}", "[]", "null", "words", #"{"format":"com.shadow.apps.folio.blocks"}"#, #"{"format":"other","version":1,"blocks":[]}"#,
    #"{"format":"com.shadow.apps.folio.blocks","version":2,"blocks":[]}"#,
    #"{"format":"com.shadow.apps.folio.blocks","version":1,"blocks":[{"type":"paragraph"}]}"#,
    #"{"format":"com.shadow.apps.folio.blocks","version":1,"blocks":[{"id":"x","type":"paragraph"}]}"#,
  ])
  func shouldRefuseWhatIsNoCopy(_ text: String) { #expect { try BlockClipboard.branches(in: Data(text.utf8)) } throws: { ($0 as? FolioError)?.reason == .clipboardUnreadable } }

  /// The form is read by other builds, so it never changes without a new version.
  @Test func shouldKeepTheFormItIsWrittenIn() throws {
    let id = "00000000-0000-7000-8000-000000000001"
    let text =
      #"{"blocks":[{"id":"\#(id)","text":["a"],"type":"todo","checked":true},{"depth":1,"id":"\#(id.dropLast())2","type":"image","attributes":{"width":500}}],"format":"com.shadow.apps.folio.blocks","version":1}"#
    let branches = try BlockClipboard.branches(in: Data(text.utf8))
    expect(outline(branches), is: "todo[x] a\n  image width=500")
    #expect(try CanonicalJSON.decode(BlockClipboard.data(branches)) == CanonicalJSON.decode(Data(text.utf8), mode: .lenient))
  }

  @Test func shouldMendDepthsThatSkipALevel() {
    var list = FlatBranches()
    for depth in [3, 5, 1, -2, 1] { list.entries.append(FlatBranches.Entry(depth: depth, block: Block(.paragraph, RichText("\(depth)")))) }
    expect(outline(list.branches), is: "paragraph 3\n  paragraph 5\n  paragraph 1\nparagraph -2\n  paragraph 1")
  }
}
