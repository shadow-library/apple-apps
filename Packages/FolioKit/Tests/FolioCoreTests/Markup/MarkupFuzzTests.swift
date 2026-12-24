import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

/// Every reader takes any text: what it cannot make sense of stays visible, and the time grows only with the length.
@Suite("Markup fuzzing", TestTimeLimit.property)
struct MarkupFuzzTests {
  private static let markdown = [
    "# ", "- ", "1. ", "> ", "```", "~~~", "    ", "\t", "\n", "\n\n", "  \n", "*", "**", "_", "~~", "==", "`", "``", "[", "]", "](", ")", "![", "[[", "]]", "<", ">", "|",
    "| --- |", "---", "***", "===", "$", "$$", "\\", "&amp;", "&#x", ";",
    "<details>", "</details>", "<summary>", "</summary>", "<aside>", "</aside>", "<u>", "</u>", "<br>", "<!--", "-->", "<!-- folio:columns -->", "<!-- folio:column 300 -->",
    "<!-- /folio:columns -->", "<!-- folio:nested -->", "<!-- /folio:nested -->",
    "<!-- folio:callout color=red icon=x -->", "[x] ", "[ ] ", "[!NOTE]", "[^1]:", "[a]: b", "https://a.example", "www.", "a@b.c", "<table>", "<div>", "word", " ", "é", "\u{301}",
    "👩‍👩‍👧", "\u{0}", "\r",
  ]

  private static let html = [
    "<p>", "</p>", "<div>", "</div>", "<ul>", "</ul>", "<ol>", "<li>", "</li>", "<table>", "</table>", "<tr>", "<td>", "<td colspan=99999 rowspan=99999>", "<th scope=row>",
    "</td>", "<thead>", "<caption>", "<b>", "</b>", "<i style='color:red'>", "</i>", "<a href='x'>",
    "<a href=\"javascript:x\">", "</a>", "<br>", "<hr/>", "<img src=a.png>", "<img src='data:image/png;base64,AA'>", "<h1>", "</h1>", "<h6>", "<pre>", "</pre>",
    "<code class=language-x>", "</code>", "<details>", "<summary>", "</summary>", "</details>", "<blockquote>", "</blockquote>",
    "<input type=checkbox checked>", "<label>", "<span class='selected-value select-value-color-red'>", "</span>", "<table class='collection-content'>", "<table class=properties>",
    "<div class=callout>", "<div class=column-list>", "<div class=column style='width:50%'>",
    "<ul class=to-do-list>", "<ul class=toggle>", "<div class=indented>", "<a class=bookmark href=x>", "<figure>", "<figcaption>", "</figure>", "<time datetime=2026-01-01>",
    "</time>", "<title>", "</title>", "<script>", "</script>", "<style>", "<svg>", "<math>", "<annotation>", "<!--", "-->",
    "<![CDATA[", "<!doctype html>", "&amp;", "&#x41;", "&", "<", ">", "'", "\"", "=", "/", "word", " ", "\n", "é\u{301}", "\u{0}", "<p", "<x-y z>",
  ]

  @Test func shouldReadAnyMarkdown() throws {
    try forAll(iterations: 4000) { generator in
      let text = (0..<generator.int(in: 0...60)).map { _ in generator.chance(0.03) ? generator.unicodeString(maxLength: 6) : generator.pick(from: Self.markdown) }.joined()
      var options = MarkdownReader.Options()
      options.keepsLineBreaks = generator.chance(0.5)
      options.readsIndentedCode = generator.chance(0.7)
      options.takesTitle = generator.chance(0.5)
      options.resolver = MarkupWorld.resolver
      let first = try MarkdownReader.read(text, options: options).branches
      try Self.check(first)
      // What was read can be said again in both formats.
      var writing = MarkdownWriter.Options()
      writing.links = MarkupWorld.links
      let again = MarkdownWriter.text(of: first, options: writing)
      try Self.check(try MarkdownReader.read(again).branches)
      try Self.check(try HTMLReader.read(HTMLWriter.document(first)).branches)
      _ = PlainTextWriter.text(of: first)
    }
  }

  @Test func shouldReadAnyHTML() throws {
    try forAll(iterations: 4000) { generator in
      let text = (0..<generator.int(in: 0...60)).map { _ in generator.chance(0.03) ? generator.unicodeString(maxLength: 6) : generator.pick(from: Self.html) }.joined()
      // HTML has no control characters, so the writer leaves them out.
      let hasControls = text.unicodeScalars.contains { $0 != "\n" && $0.properties.generalCategory == .control }
      let document = try HTMLReader.document(text) { $0.takesTitle = generator.chance(0.5) }
      try Self.check(document.branches)
      for table in document.tables { #expect(table.rows.allSatisfy { $0.count == table.columns.count }) }
      _ = MarkdownWriter.text(of: document.branches)
      // A page once read stays as it is however often it is written and read.
      var writing = HTMLWriter.Options()
      writing.links = MarkupWorld.links
      let again = try HTMLReader.document(HTMLWriter.document(document.branches, options: writing)).branches
      if !hasControls, let mismatch = OutlineMismatch(document.branches, again, text) { throw mismatch }
    }
  }

  @Test func shouldReadAnyBytes() throws {
    try forAll(iterations: 1500) { generator in
      let data = generator.data(count: generator.int(in: 0...200))
      let text = String(decoding: data, as: UTF8.self)
      try Self.check(try MarkdownReader.read(text).branches)
      try Self.check(try HTMLReader.read(text).branches)
      try Self.check(try PlainTextReader.read(text))
      let table = try CSVReader.read(text)
      #expect(table.rows.allSatisfy { $0.count == table.width })
      _ = ColumnTypeGuesser.guess(table.column(0))
      _ = try? PasteboardReader.read(PasteboardItems(blocks: data, html: data, text: text, url: text))
    }
  }

  /// Blocks are where the page can hold them, and no attribute is out of its range.
  private static func check(_ branches: [BlockBranch], in parent: BlockType? = nil, _ depth: Int = 0) throws {
    try #require(depth < 200)
    for branch in branches {
      let type = try #require(branch.block.type.known)
      if let required = type.requiredParent { #expect(parent == required, "\(type) in \(String(describing: parent))") }
      if parent == .table { #expect(type == .tableRow) }
      if parent == .columns { #expect(type == .column) }
      if !branch.children.isEmpty { #expect(type.acceptsChildren || type == .table || type == .columns, "\(type) has children") }
      for case .url(let address) in branch.block.text.targets { #expect(MarkupAddress.isAllowed(address)) }
      try check(branch.children, in: type, depth + 1)
    }
  }

  /// The seconds of work, which other programs on the machine do not add to.
  private static func time(_ work: () throws -> Void) rethrows -> Double {
    func now() -> Double {
      var time = timespec()
      clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
      return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }
    let start = now()
    try work()
    return now() - start
  }

  @Test(arguments: [
    "[", "![", "[[", "*", "**a ", "*a **b ", "_a", "~~a ", "==", "`", "`a``b", "<", "<a ", "<!--", "&", "\\", "[a](", "[a](<b", "[a][", "[a]: ", "[a]: b\n", "> ", "- ", "- a\n",
    "1. ", "* * ", "> - ", "    ", "\t", "|", "|a", "a|b\n-|-\n", "$", "$a ", "$$", "$$\n", "<details>\n", "<aside>\n",
    "<div>\n", "<u>", "</u>", "https://a", "a@b.", "www.a.", "<!-- folio:columns -->\n", "<!-- folio:nested -->\n", "```\n", "```a\n~~~\n", "\n", "a\n", "\u{301}", "a\u{0}", "*_",
    "**a*_b_",
  ])
  func shouldTakeMarkdownInTimeOfItsLength(_ piece: String) {
    let text = String(repeating: piece, count: 60_000 / piece.utf8.count)
    let time = Self.time { _ = try? MarkdownReader.read(text) }
    #expect(time < 4, "\(piece.debugDescription) took \(time)")
  }

  @Test(arguments: [
    "<", "</", "<a", "<a ", "<a b='", "<a b=c ", "&", "&amp", "&#", "<!--", "<!", "<b>", "<b><i>", "</b>", "<p>", "<p><b>", "<div>", "<ul><li>", "<table>", "<table><tr><td>",
    "<td>", "<tr><td colspan=1000>x", "<td rowspan=1000>x<tr>", "<a href=x>", "<details><summary>", "<script>", "<title>", "<pre>", "<br>", " ", "a ", "\n",
    "<img src=x>", "<span style='color:red;'>", "<b></i>", "<h1>", "<blockquote>", "<div class=column-list><div class=column>", "<time>", "<svg>",
  ])
  func shouldTakeHTMLInTimeOfItsLength(_ piece: String) {
    let text = String(repeating: piece, count: 60_000 / piece.utf8.count)
    let time = Self.time { _ = try? HTMLReader.read(text) }
    #expect(time < 4, "\(piece.debugDescription) took \(time)")
  }

  @Test(arguments: ["\"", "\"a,", "\"a\n", "\"\"", ",", "\"\",\"", "\n", "a"])
  func shouldTakeCSVInTimeOfItsLength(_ piece: String) {
    let text = String(repeating: piece, count: 200_000 / piece.utf8.count)
    let time = Self.time { _ = try? CSVReader.read(text) }
    #expect(time < 4, "\(piece.debugDescription) took \(time)")
  }

  /// Eight times the text may take three times as much longer as it should; work that grows with the square takes eight times as much.
  private static func check(_ piece: String, after start: String = "", _ read: (String) throws -> Void) throws {
    func time(_ count: Int) throws -> Double {
      let text = start + String(repeating: piece, count: count)
      return try Self.time { try read(text) }
    }
    let short = try time(10_000 / piece.utf8.count + 1)
    let long = try time(80_000 / piece.utf8.count + 8)
    #expect(long < short * 24 + 0.2, "\(start)\(piece.debugDescription) took \(short), then \(long)")
  }

  @Test func shouldReadLongPagesInTimeOfTheirLength() throws {
    for piece in ["<tr><td>a</td><td>b</td></tr>", "<td>a</td>", "<span class=selected-value>a</span>", "<caption><b>a</b></caption>"] {
      try Self.check(piece, after: "<table class=collection-content><tr><td>") { _ = try HTMLReader.read($0) }
    }
    for piece in ["a<br>", "<p>a</p>", "<li>a", "<b>a</b><i>b</i>"] {
      for start in ["", "<table><tr><td>a</td><td>", "<figure><figcaption>", "<details><summary>", "<aside>"] {
        try Self.check(piece, after: start) { _ = try HTMLReader.read($0) }
      }
    }
    for piece in ["a\n", "a *b*\n", "| a | b |\n", "- a\n", "> a\n"] {
      for start in ["", "| a | b |\n| - | - |\n", "- a\n", "<details>\n", "<details><summary>", "[a]: "] { try Self.check(piece, after: start) { _ = try MarkdownReader.read($0) } }
    }
  }

  /// Every reader joins its words into texts this way.
  @Test func shouldJoinSpansInTimeOfTheirLength() throws {
    try Self.check("a") { #expect(RichText(Array(repeating: InlineSpan("a word "), count: $0.utf8.count)).spans.count == 1) }
  }

  @Test func shouldWriteLongPagesInTimeOfTheirLength() throws {
    let words = SamplePage.text("a ") + SamplePage.text("b", .bold)
    for make in [{ SamplePage.table([Array(repeating: words, count: $0)]) }, { SamplePage.table(Array(repeating: [words, words], count: $0)) }] as [(Int) -> BlockBranch] {
      try Self.check("a") { text in
        let branches = [make(text.utf8.count / 20)]
        _ = MarkdownWriter.text(of: branches)
        _ = HTMLWriter.document(branches)
        _ = PlainTextWriter.text(of: branches)
        _ = try BlockClipboard.branches(in: BlockClipboard.data(branches))
      }
    }
  }
}
