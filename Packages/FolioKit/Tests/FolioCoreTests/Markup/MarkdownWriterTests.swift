import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

/// One of every block, as a page of the owner would have them.
enum SamplePage {
  static func text(_ words: String, _ marks: TextMarks = [], color: FolioColor? = nil, highlight: FolioColor? = nil, _ target: InlineTarget? = nil) -> RichText {
    RichText(words, InlineStyle(marks: marks, color: color, highlight: highlight, target: target))
  }

  static func block(_ type: BlockType, _ text: RichText = .empty, _ change: (inout Block) -> Void = { _ in }) -> Block {
    var block = Block(type, text)
    change(&block)
    return block
  }

  static func table(_ rows: [[RichText]], header: Bool = true) -> BlockBranch {
    BlockMaker(resolver: MarkupResolver(), makeID: { UUID.v7() }).table(rows, hasHeaderRow: header)
  }

  static var branches: [BlockBranch] {
    [
      BlockBranch(block(.heading1, "Trip to Rome")),
      BlockBranch(
        block(
          .paragraph,
          text("Pack ") + text("light", .bold) + text(", see ") + text("the list", [], .page(MarkupWorld.page)) + text(" and ") + text("the site", [], .url("https://rome.example"))
            + text("."))),
      BlockBranch(block(.bulleted, "Shirts"), [BlockBranch(block(.bulleted, "White")), BlockBranch(block(.paragraph, "Not the blue ones"))]),
      BlockBranch(block(.bulleted, "Shoes")),
      BlockBranch(block(.numbered, "Fly")),
      BlockBranch(block(.numbered, "Sleep")),
      BlockBranch(block(.todo, "Passport") { $0.isChecked = true }),
      BlockBranch(block(.todo, "Money")),
      BlockBranch(block(.toggle, "Addresses"), [BlockBranch(block(.paragraph, "Via Appia 1"))]),
      BlockBranch(block(.quote, "All roads\nlead there")),
      BlockBranch(block(.callout, "Book early") { $0.attributes.icon = .emoji("💡") }),
      BlockBranch(block(.code, "let rome = 1\n\nprint(rome)") { $0.attributes.language = "swift" }),
      BlockBranch(block(.divider)),
      BlockBranch(
        block(.image) { image in
          image.attributes.file = MarkupWorld.file("forum 1.png")
          image.attributes.caption = "The Forum"
        }),
      BlockBranch(block(.file) { $0.attributes.file = MarkupWorld.file("ticket.pdf") }),
      BlockBranch(
        block(.bookmark) { bookmark in
          bookmark.attributes.url = "https://rome.example/map"
          bookmark.attributes.linkTitle = "Map"
          bookmark.attributes.linkSummary = "Of the center"
        }),
      BlockBranch(block(.pageLink) { $0.attributes.page = MarkupWorld.page }),
      table([["Day", "Plan"], ["1", text("Forum | Palatine", .italic)]]),
      BlockBranch(
        block(.columns),
        [
          BlockBranch(block(.column) { $0.attributes.columnPermille = 400 }, [BlockBranch(block(.paragraph, "Left"))]),
          BlockBranch(block(.column), [BlockBranch(block(.paragraph, "Right"))]),
        ]),
    ]
  }
}

@Suite("Markdown writing", TestTimeLimit.quick)
struct MarkdownWriterTests {
  private func written(_ branches: [BlockBranch], markers: Bool = false, _ change: (inout MarkdownWriter.Options) -> Void = { _ in }) -> String {
    var options = MarkdownWriter.Options()
    options.links = MarkupWorld.links
    options.writesMarkers = markers
    change(&options)
    return MarkdownWriter.text(of: branches, options: options)
  }

  private func text(_ words: RichText) -> String { written([BlockBranch(Block(.paragraph, words))]) }

  @Test func shouldWriteAPageThatReadsWell() {
    let wanted = """
      # Trip to Rome

      Pack **light**, see [the list](Other%20Page.md) and [the site](https://rome.example).

      - Shirts
        - White

        Not the blue ones

      - Shoes

      1. Fly
      2. Sleep

      - [x] Passport
      - [ ] Money

      <details>
      <summary>Addresses</summary>

      Via Appia 1

      </details>

      > All roads\\
      > lead there

      > [!TIP]
      > Book early

      ```swift
      let rome = 1

      print(rome)
      ```

      ---

      ![The Forum](files/forum%201.png)

      [ticket.pdf](files/ticket.pdf)

      [Map](https://rome.example/map "Of the center")

      [Other Page.md](Other%20Page.md)

      | Day | Plan |
      | --- | --- |
      | 1 | _Forum \\| Palatine_ |

      Left

      Right

      """
    expect(written(SamplePage.branches), is: wanted)
  }

  @Test func shouldPutNoTraceOfTheAppInWhenAskedNotTo() {
    #expect(!written(SamplePage.branches).contains("<!--"))
    #expect(written(SamplePage.branches, markers: true).contains("<!--"))
  }

  @Test func shouldEscapeOnlyWhatWouldBeRead() {
    #expect(text("a * b, 2*3, snake_case, 5 < 6 & 7 > 6, #1, [x], 50% (a) 1-2 + $5!") == "a * b, 2\\*3, snake_case, 5 < 6 & 7 > 6, #1, [x], 50% (a) 1-2 + $5!\n")
    #expect(text("# no heading") == "\\# no heading\n")
    #expect(text("- no list") == "\\- no list\n")
    #expect(text("1. no list") == "1\\. no list\n")
    #expect(text("*no emphasis*") == "\\*no emphasis\\*\n")
    #expect(text("&amp; <b>") == "\\&amp; \\<b>\n")
    #expect(text("---") == "\\---\n")
    #expect(text("[a](b)") == "\\[a](b)\n")
  }

  /// An address in plain words is a link for whoever reads the text, so it is written to be one, whole.
  @Test func shouldKeepAddressesWhole() throws {
    for (address, wanted) in [
      ("https://a.example/a_b?x=1&y=2", "https://a.example/a_b?x=1&y=2"), ("https://a.example/~ada/~b", "<https://a.example/~ada/~b>"),
      ("https://a.example/*a*b", "<https://a.example/*a*b>"),
      ("https://a.example/?a=1&copy;=2", "<https://a.example/?a=1&copy;=2>"), ("www.a.example/x~y~z", "www.a.example/x\\~y\\~z"),
    ] {
      let written = text(RichText("See \(address) or 5 ~ 6 ~ 7."))
      #expect(written == "See \(wanted) or 5 ~ 6 ~ 7.\n")
      let read = try #require(try MarkdownReader.read(written).branches.first?.block.text)
      #expect(read.plain == "See \(address) or 5 ~ 6 ~ 7.")
      #expect(read.targets.count == 1)
    }
    #expect(text(SamplePage.text("https://a.example", [], .url("https://a.example")) + SamplePage.text("\n")) == "<https://a.example><br>\n")
  }

  @Test func shouldKeepStylesAtTheEdgesOfWords() {
    #expect(text(SamplePage.text("bold ", .bold) + SamplePage.text("plain")) == "**bold** plain\n")
    #expect(text(SamplePage.text("in", .bold) + SamplePage.text("side")) == "**in**side\n")
    #expect(text(SamplePage.text("«", .italic) + SamplePage.text("word")).contains("«"))
    #expect(text(SamplePage.text("both", [.bold, .italic]) + SamplePage.text(" b", .bold)) == "**_both_ b**\n")
    #expect(text(SamplePage.text("a`b", .code)) == "``a`b``\n")
    #expect(text(SamplePage.text("mark", highlight: .green) + SamplePage.text(" ") + SamplePage.text("under", .underline)) == "==mark== <u>under</u>\n")
  }

  @Test func shouldDropColorsAndSayTheirWords() { #expect(text(SamplePage.text("red", color: .red)) == "red\n") }

  @Test func shouldWriteTheHead() throws {
    let fields = [
      MarkupField("tags", ["a", "b, c"]), MarkupField("due", "2026-03-09"), MarkupField("note", "yes: \"no\"\nnext"), MarkupField("empty", []), MarkupField("number", "007"),
    ]
    let text = written([BlockBranch(Block(.paragraph, "Body"))]) { options in
      options.frontMatter = fields
      options.title = "A # title"
    }
    #expect(text.hasPrefix("---\n"))
    let document = try MarkdownReader.read(text)
    #expect(document.frontMatter == fields)
    expect(outline(document.branches), is: "heading_1 A # title\nparagraph Body")
  }

  /// Names and texts of any signs, combining accents after a quotation mark or the hyphen of a list included.
  @Test func shouldReadBackEveryHead() throws {
    let accent = "\u{301}"
    let signs = ["\"", "'", "\\", ":", ": ", " #", "-", "- ", ",", "[", "]", "n", " ", accent, "a"]
    try forAll(iterations: 300) { generator in
      func text(_ generator: inout SeededGenerator) -> String {
        let text = (0..<generator.int(in: 1...6)).map { _ in generator.chance(0.2) ? generator.unicodeString(maxLength: 3) : generator.pick(from: signs) }.joined()
        return text.withPlainBreaks.replacing("\0", with: "")
      }
      let fields = (0..<generator.int(in: 1...5)).map { number in
        let name = "\(generator.chance(0.7) ? text(&generator).split(whereSeparator: \.isNewline).joined() : "")\(number)"
        let values = (0..<generator.int(in: 0...3)).map { _ in text(&generator) }
        return MarkupField(name, values, isList: generator.chance(0.5))
      }
      let text = written([]) { $0.frontMatter = fields }
      let read = try MarkdownReader.read(text).frontMatter
      if read != fields { throw FolioError(.markupUnreadable, "\(read) in place of \(fields) from \(text)") }
    }
    let long = MarkupField(String(repeating: "long ", count: 60) + "name", "value")
    #expect(try MarkdownReader.read(written([]) { $0.frontMatter = [long] }).frontMatter == [long])
  }

  @Test func shouldNotOpenAHeadWithADivider() throws {
    let text = written([BlockBranch(Block(.divider)), BlockBranch(Block(.paragraph, "a: b")), BlockBranch(Block(.divider))])
    #expect(try MarkdownReader.read(text).frontMatter.isEmpty)
    expect(try MarkdownReader.outline(text), is: "divider\nparagraph a: b\ndivider")
  }

  @Test func shouldWriteWhatABlockShowsFromElsewhere() {
    let synced = SamplePage.block(.synced)
    let view = SamplePage.block(.databaseView) { $0.attributes.page = MarkupWorld.page }
    let shown = [BlockBranch(Block(.paragraph, "From elsewhere"))]
    #expect(written([BlockBranch(synced)]) { $0.links.expansion = { $0.type == .synced ? shown : nil } } == "From elsewhere\n")
    #expect(written([BlockBranch(view)]) == "[Other Page.md](Other%20Page.md)\n")
    #expect(written([BlockBranch(view)]) { $0.links.expansion = { _ in [SamplePage.table([["Name"], ["Row"]])] } } == "| Name |\n| --- |\n| Row |\n")
    #expect(written([BlockBranch(synced)]).isEmpty)
  }

  @Test func shouldEndWhenABlockShowsItself() {
    let synced = SamplePage.block(.synced)
    let text = written([BlockBranch(synced)]) { $0.links.expansion = { _ in [BlockBranch(Block(.paragraph, "once")), BlockBranch(synced)] } }
    #expect(text == "once\n")
  }

  @Test func shouldKeepFencesClosed() throws {
    let code = "```\ninside\n````\n"
    let text = written([BlockBranch(Block(.code, RichText(code))), BlockBranch(Block(.paragraph, "after"))])
    let branches = try MarkdownReader.read(text).branches
    #expect(branches.map(\.block.text.plain) == [code, "after"])
  }

  @Test func shouldUseTheNamesOfNowForMentions() {
    let words = SamplePage.text("Old name", [], .page(MarkupWorld.page)) + SamplePage.text(" on ") + SamplePage.text("Monday", [], .date(DateValue(CivilDate(dayNumber: 0))))
    let text = written([BlockBranch(Block(.paragraph, words))]) { options in
      options.links.page = { _, _ in MarkupLink(address: nil, title: "New name") }
      options.links.date = { date, _ in date.text }
    }
    #expect(text == "New name on 1970-01-01\n")
  }

  @Test func shouldNeverWriteAnAddressThatRunsScripts() {
    #expect(text(SamplePage.text("x", [], .url("javascript:alert(1)"))) == "x\n")
    let bookmark = SamplePage.block(.bookmark) { $0.attributes.url = "java\nscript:alert(1)" }
    #expect(!written([BlockBranch(bookmark)]).contains("]("))
  }

  @Test func shouldKeepTypesOfANewerBuildReadable() {
    let block = Block(id: .new(), type: StoredChoice(rawValue: "hologram"), text: "Words", attributes: BlockAttributes(), isChecked: false)
    #expect(written([BlockBranch(block, [BlockBranch(Block(.paragraph, "child"))])]).hasPrefix("Words\n"))
  }

  /// An icon's name comes from a file or another device, so it can be anything.
  @Test func shouldKeepAnIconFromEndingItsComment() throws {
    for icon in [PageIcon.symbol("x --> <b>", .red), .emoji("--> x"), .symbol("", nil), .symbol("a,b", nil)] {
      let callout = SamplePage.block(.callout, "Words") { $0.attributes.icon = icon }
      let text = MarkdownWriter.text(of: [BlockBranch(callout)])
      #expect(text == "<!-- folio:callout -->\n> [!NOTE]\n> Words\n")
      #expect(try MarkdownReader.read(text).branches.map(\.block.text) == ["Words"])
    }
  }
}
