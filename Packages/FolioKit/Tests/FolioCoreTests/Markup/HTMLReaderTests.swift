import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("HTML reading", TestTimeLimit.quick)
struct HTMLReaderTests {
  private func check(_ html: String, _ wanted: String, _ location: SourceLocation = #_sourceLocation) throws { expect(try HTMLReader.outline(html), is: wanted, location) }

  @Test func shouldReadTheBlocksOfAPage() throws {
    try check(
      "<h1>One</h1><h2>Two</h2><h5>Five</h5><p>Text<br>line</p><hr><blockquote><p>Said</p><p>more</p></blockquote><pre><code class='language-js'>a &lt; b\n  c\n</code></pre>",
      "heading_1 One\nheading_2 Two\nheading_3 Five\nparagraph Text⏎line\ndivider\nquote Said\n  paragraph more\ncode language=js a < b⏎  c")
    try check("loose text<div>in a div</div>tail<section><article>deep</article></section>", "paragraph loose text\nparagraph in a div\nparagraph tail\nparagraph deep")
  }

  @Test func shouldCollapseWhiteSpaceAsABrowserDoes() throws {
    try check("<p>  a\n\n  b <b> c </b> d  </p>", "paragraph a b {b:c }d")
    try check("<p>a<b> b</b></p><p>&nbsp;x</p>", "paragraph a{b: b}\nparagraph \u{A0}x")
    try check("<p style='white-space: pre-wrap'>  a\n b</p>", "paragraph   a⏎ b")
    try check("<p>a</p>\n\n<p> </p><p><br></p><p>b</p>", "paragraph a\nparagraph\nparagraph b")
  }

  @Test func shouldReadStylesFromElementsAndFromCSS() throws {
    try check(
      "<b>b</b> <strong>s</strong> <i>i</i> <em>e</em> <u>u</u> <s>s</s> <del>d</del> <code>c</code> <mark>m</mark>",
      "paragraph {b:b} {b:s} {i:i} {i:e} {u:u} {s:s} {s:d} {c:c} {=yellow:m}")
    try check(
      "<span style='font-weight:700'>b</span> <span style='font-style: italic; text-decoration: underline line-through'>all</span> <b style='font-weight:normal'>none</b>",
      "paragraph {b:b} {ius:all} none")
    try check(
      "<span style='color:#d32f2f'>red</span> <span style='color: rgb(30, 30, 30)'>dark</span> <span style='background-color:#fff59d'>marked</span> <span style='background:white'>white</span>",
      "paragraph {.red:red} dark {=yellow:marked} white")
  }

  @Test func shouldNestLists() throws {
    try check(
      "<ul><li>a<ul><li>b</li></ul></li><li><p>c</p><p>d</p></li></ul><ol start=3><li>one<li>two</ol>",
      "bulleted a\n  bulleted b\nbulleted c\n  paragraph d\nnumbered one\nnumbered two")
    try check("<ul><li>a</li><ul><li>wrongly nested</li></ul></ul>", "bulleted a\n  bulleted wrongly nested")
    try check("<ul class='contains-task-list'><li><input type=checkbox checked> done</li><li><label><input type=\"checkbox\"> open</label></li></ul>", "todo[x] done\ntodo[ ] open")
    try check("<dl><dt>Term</dt><dd>Meaning</dd></dl>", "paragraph {b:Term}\nparagraph Meaning")
  }

  @Test func shouldReadTablesWithSpansAndHeaders() throws {
    try check(
      "<table><caption>Cap</caption><thead><tr><th>A</th><th colspan=2>B</th></tr></thead><tbody><tr><td rowspan=2>1</td><td>2</td><td>3</td></tr><tr><td>4</td><td>5</td></tr></tbody></table>",
      "table headerRow caption=Cap\n  table_row A | B\n  table_row 1 | 2 | 3\n  table_row  | 4 | 5")
    try check("<table><tr><th>A</th><td>1</td></tr><tr><th>B</th><td>2</td></tr></table>", "table headerColumn\n  table_row A | 1\n  table_row B | 2")
    try check(
      "<table><tr><td><p>a</p><p>b</p></td><td><ul><li>c</li><li>d</li></ul></td></tr></table>",
      try HTMLReader.outline("<table><tr><td>a<br>b</td><td>• c<br>• d</td></tr></table>"))
  }

  @Test func shouldTakeTablesThatOnlyArrangeApart() throws {
    try check("<table role=presentation><tr><td><h1>Head</h1><p>text</p></td><td>side</td></tr></table>", "heading_1 Head\nparagraph text\nparagraph side")
    try check("<table><tr><td><p>only</p><ul><li>one</li></ul></td></tr></table>", "paragraph only\nbulleted one")
  }

  @Test func shouldAskTheResolverAboutLinksAndPictures() throws {
    try check(
      "<p><a href='Other%20Page.html'>Other</a></p><p>See <a href='Other%20Page.html'><b>it</b></a> or <a href='https://a.example'>a <i>b</i></a></p>",
      "paragraph {→page:Other}\nparagraph See {b→page:it} or {→https://a.example:a }{i→https://a.example:b}")
    try check(
      "<figure><img src='pic/a.png' alt='Alt' width=300><figcaption>Cap <b>b</b></figcaption></figure><img src='https://a.example/b.gif' alt='Remote'>",
      "image file=a.png caption=Cap {b:b}\nparagraph {→https://a.example/b.gif:Remote}")
    try check("<a href='files/r.pdf'>Report</a>", "file file=r.pdf caption=Report")
  }

  @Test func shouldDropWhatCouldRun() throws {
    try check(
      "<script>alert(1)</script><style>p{}</style><p onclick='x()'>a <a href='javascript:alert(1)'>b</a> <a href=' JAVA\tSCRIPT:x'>c</a> <a href='data:text/html,x'>d</a></p><iframe src=x></iframe><noscript>n</noscript><template>t</template>",
      "paragraph a b c d")
    try check("<a href='java&#x73;cript:alert(1)'>x</a><img src='javascript:1' alt='y'><svg><script>1</script></svg>", "paragraph xy")
  }

  @Test func shouldOfferSmallPicturesInTheText() throws {
    let offered = LockedStrings()
    _ = try HTMLReader.document("<img src='data:image/png;base64,iVBORw0KGgo='><img src='data:image/png;base64,\(String(repeating: "A", count: 20 << 20))'>") {
      $0.resolver.file = { address in
        offered.append(String(address.prefix(30)))
        return nil
      }
    }
    #expect(offered.all == ["data:image/png;base64,iVBORw0K"])
  }

  @Test func shouldTellWhereLinksIntoADocumentLead() throws {
    let document = try HTMLReader.document(
      "<p>Top</p><section id='part'><h2 id=start>One</h2><p><a name='mid'></a>Two <b id=bold>three</b></p></section><ul><li id=item>Four</li></ul><p id=end></p>")
    let words = Dictionary(uniqueKeysWithValues: BlockTree(.new(), document.branches).placed.values.map { ($0.block.id, $0.block.text.plain) })
    #expect(document.anchors.compactMapValues { words[$0] } == ["part": "One", "start": "One", "mid": "Two three", "bold": "Two three", "item": "Four"])
  }

  @Test func shouldReadTheHeadOfADocument() throws {
    let document = try HTMLReader.document(
      "<!DOCTYPE html><html lang='de'><head><title> A &amp; B\n</title><meta name='author' content='Ada'><meta property='og:title' content='O'><meta charset=utf-8></head><body><h1>A & B</h1><p>x</p></body></html>"
    ) { $0.takesTitle = true }
    #expect(document.title == "A & B")
    #expect(document.language == "de")
    #expect(document.meta["author"]?.text == "Ada")
    expect(outline(document.branches), is: "paragraph x")
  }

  @Test func shouldReadANotionExport() throws {
    let document = try HTMLReader.document(String(decoding: Fixture.data("markup/notion-export.html"), as: UTF8.self))
    #expect(document.title == "Page")
    #expect(document.icon == .emoji("🧪"))
    #expect(document.cover?.name == "cover.jpg")
    #expect(document.summary == "About it")
    let wanted = """
      paragraph text
      todo[x] Done
        paragraph child
      todo[ ] Open
      toggle Toggle
        paragraph x
      columns
        column share=625
          paragraph L
        column share=375
          paragraph R
      callout color=gray icon=💡 Callout
        paragraph more
      bookmark url=https://b.example title=T summary=D caption=cap
      code language=swift let a = 1⏎⏎let b = 2
      image file=img.png caption=Fig
      code language=latex e=mc^2
      paragraph Inline {c:x^2} done
      table headerRow
        table_row Name | Kind | When | OK
        table_row {→page:Row} | K1 | {→2026-03-09:March 9, 2026} | ☐
      page_link page
      table headerRow headerColumn
        table_row A | B
        table_row 1 | 2
      contents
      heading_1 toggle Toggle H1
        paragraph in
      file file=file.pdf
      paragraph a {.red:x} {=yellow:y} {s:z} {u:u} {→2026-03-09T09:30/2026-03-10:March 9, 2026 9:30 AM → March 10, 2026} @Name
      divider
      quote q
      paragraph color=red red
      paragraph {=red:redb}
      paragraph parent
        paragraph kid
      heading_2 H2
      """
    expect(outline(document.branches), is: wanted)

    let properties = try #require(document.tables.first { $0.role == .properties })
    #expect(properties.columns == [.init(name: "Tags", type: .multiSelect), .init(name: "Done", type: .checkbox), .init(name: "Due", type: .date)])
    #expect(properties.rows.count == 1)
    #expect(properties.rows[0][0].options == [.init(name: "A", color: .blue), .init(name: "B", color: .red)])
    #expect(properties.rows[0][1].isChecked == true)

    let collection = try #require(document.tables.first { $0.role == .collection })
    #expect(collection.title == "DB")
    #expect(collection.columns.map(\.name) == ["Name", "Kind", "When", "OK"])
    #expect(collection.rows[0][0].text.targets == [.page(MarkupWorld.page)])
    #expect(collection.rows[0][1].options == [.init(name: "K1", color: .pink)])
    #expect(collection.rows[0][3].isChecked == false)
    #expect(document.branches.contains { $0.block.id == collection.block })
  }

  @Test func shouldReadWhatOtherProgramsCopy() throws {
    // A word processor in the browser wraps everything in a bold element that is not bold.
    try check(
      "<meta charset='utf-8'><b style=\"font-weight:normal;\" id=\"docs-internal-guid-1\"><p dir=\"ltr\" style=\"line-height:1.38;margin-top:0pt;\"><span style=\"font-size:11pt;color:#000000;background-color:transparent;font-weight:700;white-space:pre-wrap;\">Bold</span><span style=\"font-size:11pt;color:#000000;font-weight:400;white-space:pre-wrap;\"> text</span></p><ul style=\"margin-top:0;\"><li dir=\"ltr\" style=\"list-style-type:disc;\" aria-level=\"1\"><p role=\"presentation\"><span style=\"font-weight:400;\">Item</span></p></li></ul></b><br class=\"Apple-interchange-newline\">",
      "paragraph {b:Bold} text\nbulleted Item")
    // A browser writes the look of each letter beside it.
    try check(
      "<meta charset='utf-8'><span style=\"color: rgb(32, 33, 34); font-family: sans-serif; font-size: 16px; font-weight: 400; background-color: rgb(255, 255, 255); display: inline !important; float: none;\">Plain words and<span>&nbsp;</span></span><a href=\"https://a.example/x\" style=\"color: rgb(51, 102, 204); text-decoration: none;\">a link</a>",
      "paragraph Plain words and\u{A0}{→https://a.example/x:a link}")
    // A spreadsheet.
    try check(
      "<html xmlns:o='urn:x'><head><style><!--td{color:black}--></style></head><body><!--StartFragment--><table border=0><col width=64><tr height=20><td class=xl65>Name</td><td>Sum</td></tr><tr><td>Ada</td><td align=right>36</td></tr></table><!--EndFragment--></body></html>",
      "table\n  table_row Name | Sum\n  table_row Ada | 36")
  }

  @Test func shouldReadBrokenMarkup() throws {
    try check("<p>a<p>b</b></i><div>c", "paragraph a\nparagraph b\nparagraph c")
    try check("<b>a<p>b</p>c", "paragraph {b:a}\nparagraph {b:b}\nparagraph {b:c}")
    try check("a < b && c > d <3 <", "paragraph a < b && c > d <3 <")
    try check("<p title='unclosed>x</p>", "paragraph x")
    try check("<!-- never closed <p>x</p>", "paragraph x")
    try check("</p></div>only ends<br/", "paragraph only ends<br/")
    try check("&#0;&#xD800;&#99999999;&amp&lt;&unknown;", "paragraph \u{FFFD}\u{FFFD}\u{FFFD}&<&unknown;")
  }

  @Test func shouldKeepWhatIsNestedTooDeep() throws {
    let deep = String(repeating: "<ul><li>x", count: 3000) + "end"
    let branches = try HTMLReader.document(deep).branches
    var depth = 0
    var level = branches
    while let first = level.first {
      depth += 1
      level = first.children
    }
    #expect(depth <= 2 * MarkupLimits.depth)
    #expect(FlatBranches(branches).entries.map(\.block.text.plain).joined().contains("end"))
    #expect(FlatBranches(branches).entries.map(\.block.text.plain).joined().count { $0 == "x" } == 3000)
  }

  @Test func shouldRefuseTooMuch() {
    var options = HTMLReader.Options()
    options.limits = MarkupLimits(bytes: 100, blocks: 5)
    #expect { try HTMLReader.read(String(repeating: "<p>a", count: 10), options: options) } throws: { ($0 as? FolioError)?.reason == .markupTooLarge }
    #expect { try HTMLReader.read(String(repeating: "x", count: 101), options: options) } throws: { ($0 as? FolioError)?.reason == .markupTooLarge }
  }
}
