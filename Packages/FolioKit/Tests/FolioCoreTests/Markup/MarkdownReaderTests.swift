import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Markdown reading", TestTimeLimit.quick)
struct MarkdownReaderTests {
  private func expect(_ text: String, _ wanted: String, _ location: SourceLocation = #_sourceLocation, _ change: (inout MarkdownReader.Options) -> Void = { _ in }) throws {
    FolioCoreTests.expect(try MarkdownReader.outline(text, change), is: wanted, location)
  }

  @Test func shouldReadHeadingsAndFoldDeeperOnesIntoTheThird() throws {
    try expect(
      "# One\n## Two ##\n### Three\n#### Four\n###### Six #\n#None\n####### Seven",
      "heading_1 One\nheading_2 Two\nheading_3 Three\nheading_3 Four\nheading_3 Six\nparagraph #None ####### Seven")
    try expect("Big\nwords\n===\n\nSmall\n-", "heading_1 Big words\nheading_2 Small")
    try expect("# \\#one\n#\tTab\n  ## in", "heading_1 #one\nheading_1 Tab\nheading_2 in")
  }

  @Test func shouldJoinLinesAndKeepHardBreaks() throws {
    try expect("a\nb  \nc\\\nd", "paragraph a b⏎c⏎d")
    try expect("a\nb  \nc\\\nd<br>e<br/>f", "paragraph a⏎b⏎c⏎d⏎e⏎f") { $0.keepsLineBreaks = true }
    try expect("a\r\n\r\nb\rc", "paragraph a\nparagraph b c")
  }

  @Test func shouldReadEmphasisByTheDelimiterRules() throws {
    try expect("*a* _b_ **c** __d__ ***e*** *f **g** h*", "paragraph {i:a} {i:b} {b:c} {b:d} {bi:e} {i:f }{bi:g}{i: h}")
    try expect("snake_case_word 2 * 3 * 4 **not* a*b*c", "paragraph snake_case_word 2 * 3 * 4 *{i:not} a{i:b}c")
    try expect("~~gone~~ ==marked== <u>under</u> `co``de` ``a ` b``", "paragraph {s:gone} {=yellow:marked} {u:under} {c:co``de} {c:a ` b}")
    try expect("**bold *both** text*", "paragraph {i:bold both text}")
  }

  @Test func shouldReadEscapesAndEntities() throws {
    try expect(#"\*a\* \_ \\ \a &amp; &copy; &#65; &#x42; &nope; &lt;b&gt; &nbsp;"#, "paragraph *a* _ \\ \\a & © A B &nope; <b> \u{A0}")
    try expect("`\\*&amp;`", "paragraph {c:\\*&amp;}")
  }

  @Test func shouldReadLinksInEveryForm() throws {
    try expect(
      "[a](https://a.example) [b](<https://b.example/x y> 'T') [c][r] [r][] [r]\n\n[r]: https://r.example \"Title\"",
      "paragraph {→https://a.example:a} {→https://b.example/x y:b} {→https://r.example:c} {→https://r.example:r} {→https://r.example:r}")
    try expect(
      "<https://a.b/c> <me@a.example> https://x.example/a_b, www.y.example/z) me@z.example",
      "paragraph {→https://a.b/c:https://a.b/c} {→mailto:me@a.example:me@a.example} {→https://x.example/a_b:https://x.example/a_b}, {→https://www.y.example/z:www.y.example/z}) {→mailto:me@z.example:me@z.example}"
    )
    try expect("[*a* `b`](https://a.example/(x))", "paragraph {i→https://a.example/(x):a}{→https://a.example/(x): }{c→https://a.example/(x):b}")
    try expect("[none] [x](unclosed [y]( z", "paragraph [none] [x](unclosed [y]( z")
  }

  @Test func shouldDropAddressesThatRunScripts() throws {
    try expect("[x](javascript:alert(1)) [y](JaVaScRiPt:alert(1)) [z](data:text/html,<b>) ![p](javascript:1)", "paragraph x y z p")
  }

  @Test func shouldNestListsAndTellTheirKinds() throws {
    try expect(
      "- a\n- b\n  - c\n\n    d\n  - e\n1. one\n2. two\n   > q\n* [ ] open\n* [x] done\n  1) deep",
      """
      bulleted a
      bulleted b
        bulleted c
          paragraph d
        bulleted e
      numbered one
      numbered two
        quote q
      todo[ ] open
      todo[x] done
        numbered deep
      """)
    try expect("- a\nlazy\n- \n- - b\n-\n  c", "bulleted a lazy\nbulleted\nbulleted\n  bulleted b\nbulleted c")
    try expect("text\n2. no list\n\n- list\n\n\ntext", "paragraph text 2. no list\nbulleted list\nparagraph text")
  }

  @Test func shouldReadQuotesWithEverythingInThem() throws {
    try expect("> a\nlazy\n>\n> - b\n> > c\n\n> d", "quote a lazy\n  bulleted b\n  quote c\nquote d")
  }

  @Test func shouldReadCalloutsOfGitHubObsidianAndNotion() throws {
    try expect("> [!NOTE]\n> Words\n>\n> more", "callout color=blue icon=ℹ️ Words\n  paragraph more")
    try expect("> [!warning] Title\n> body", "callout color=yellow icon=⚠️ Title\n  paragraph body")
    try expect("<aside>\n💡 Tip **here**\n\n- a\n</aside>", "callout icon=💡 Tip {b:here}\n  bulleted a")
  }

  @Test func shouldReadCode() throws {
    try expect(
      "```swift title=\"a\"\nlet a = 1\n\n  b\n```\n~~~\n```\n~~~\n\n    four\n\n    more\n\n```\nopen", "code language=swift let a = 1⏎⏎  b\ncode ```\ncode four⏎⏎more\ncode open")
    try expect("- a\n\n      code\n\n  ```\n  x\n    y\n  ```", "bulleted a\n  code code\n  code x⏎  y")
    try expect("a\n\n    b\n\n        c", "paragraph a\n  paragraph b\n    paragraph c") { $0.readsIndentedCode = false }
  }

  @Test func shouldReadTables() throws {
    try expect("| a | b |\n|---|:-:|\n| 1 | `x\\|y` | more |\n| 2 |\n\nafter", "table headerRow\n  table_row a | b\n  table_row 1 | {c:x|y} | more\n  table_row 2\nparagraph after")
    try expect("a | b\n- | -\n1 | **2**<br>3", "table headerRow\n  table_row a | b\n  table_row 1 | {b:2}⏎3")
    try expect("|  |  |\n| --- | --- |\n| 1 | 2 |", "table\n  table_row 1 | 2")
    try expect("a | b\nno table", "paragraph a | b no table")
    // A cell holds only words, so its pictures and files follow the table.
    try expect(
      "| a | b |\n|---|---|\n| ![A pier](pier.png) | see [plan](plan.pdf) |\n\nafter",
      "table headerRow\n  table_row a | b\n  table_row  | see plan\nimage file=pier.png caption=A pier\nfile file=plan.pdf\nparagraph after")
  }

  @Test func shouldGivePicturesAndFilesBlocksOfTheirOwn() throws {
    try expect("![Alt *text*](pic/a.png)", "image file=a.png caption=Alt {i:text}")
    try expect("before ![](a.png) after", "paragraph before after\nimage file=a.png")
    try expect("[Report](docs/r%20s.pdf)", "file file=r s.pdf caption=Report")
    try expect("[![Alt](a.png)](https://a.example)", "image file=a.png url=https://a.example caption=Alt")
    try expect("![Remote](https://a.example/x.gif)", "paragraph {→https://a.example/x.gif:Remote}")
    try expect("- ![](a.png)", "bulleted\n  image file=a.png")
  }

  @Test func shouldAskTheResolverAboutPages() throws {
    try expect(
      "[Other](Other%20Page.md)\n\nSee [it](Other%20Page.md#part) and [[Other]], [[Other|alias]], [[Nobody]]",
      "page_link page\nparagraph See {→block:it} and {→page:Other}, {→page:alias}, [[Nobody]]")
    try expect("![[a.png|300]]", "image file=a.png")
  }

  @Test func shouldReadToggles() throws {
    try expect(
      "<details>\n<summary>Title <b>bold</b></summary>\n\ninside\n\n- a\n\n</details>\n\nafter", "toggle Title {b:bold}\n  paragraph inside\n  bulleted a\nparagraph after")
    try expect("<details><summary><h2>Head</h2></summary>\n\nx\n</details>", "heading_2 toggle Head\n  paragraph x")
    try expect("<details open>\n<summary>a</summary>\n<details><summary>b</summary>\n\nc\n</details>\n</details>", "toggle a\n  toggle b\n    paragraph c")
  }

  @Test func shouldKeepRawHTMLInSight() throws {
    try expect(
      "<script>alert(1)</script>\n\n<!-- note -->\n\nan <blink>old</blink> tag", "paragraph <script>alert(1)</script>\nparagraph <!-- note -->\nparagraph an <blink>old</blink> tag"
    )
    try expect("H<sub>2</sub>O <kbd>K</kbd> <b>b</b> <i>i", "paragraph H₂O {c:K} {b:b} <i>i")
    try expect("<table>\n<tr><th>H</th></tr>\n<tr><td>c</td></tr>\n</table>", "table headerRow\n  table_row H\n  table_row c")
  }

  @Test func shouldReadFormulas() throws {
    try expect("$$\n\\frac{a}{b}\n$$\n\n$a_1$ costs $5 and $6", "code language=latex \\frac{a}{b}\nparagraph {c:a_1} costs $5 and $6")
  }

  @Test func shouldReadFrontMatter() throws {
    let text = "---\ntitle: \"My: page\"\ntags: [a, 'b c', d]\naliases:\n  - One\n  - Two\ndate: 2026-03-09 # day\nempty:\nnote: |\n  first\n  second\n---\n# My: page\nBody"
    var options = MarkdownReader.Options()
    let kept = try MarkdownReader.read(text, options: options)
    #expect(kept.title == "My: page")
    #expect(kept.frontMatter["Tags"]?.values == ["a", "b c", "d"])
    #expect(kept.frontMatter["aliases"]?.values == ["One", "Two"])
    #expect(kept.frontMatter["date"]?.text == "2026-03-09")
    #expect(kept.frontMatter["empty"]?.values.isEmpty == true)
    #expect(kept.frontMatter["note"]?.text == "first\nsecond")
    #expect(outline(kept.branches) == "heading_1 My: page\nparagraph Body")
    options.takesTitle = true
    #expect(outline(try MarkdownReader.read(text, options: options).branches) == "paragraph Body")
    #expect(try MarkdownReader.read("---\nshort: [a]\nlong:\n  - a\none: a\nnone: []\n---\n").frontMatter.map(\.isList) == [true, true, false, false])
    try expect("---\nno end", "divider\nparagraph no end")
    try expect("---\n\ntext\n\n---\n", "divider\nparagraph text\ndivider")
  }

  @Test func shouldTakeATitleOnlyWhenAsked() throws {
    var options = MarkdownReader.Options()
    options.takesTitle = true
    let document = try MarkdownReader.read("# The *title*\n\ntext\n\n# Next", options: options)
    #expect(document.title == "The title")
    #expect(outline(document.branches) == "paragraph text\nheading_1 Next")
    #expect(try MarkdownReader.read("text\n\n# Later", options: options).title == nil)
    // A heading has no spaces around it, and stands for a title that does.
    let spaced = try MarkdownReader.read("---\ntitle: \" Plan \"\n---\n\n# Plan\n\ntext", options: options)
    #expect(spaced.title == " Plan ")
    #expect(outline(spaced.branches) == "paragraph text")
  }

  @Test func shouldReadWhatNotionExports() throws {
    let text =
      "# Page\n\nStatus: Done\nDue: March 9, 2026\n\nText\nwith break\n\n- [x]  Done\n    - child\n        \n        nested\n- [ ]  Open\n\n[Rows](Page%20abc/Rows%20def.csv)\n\n---\n\n<aside>\n🔥 Hot\n\n</aside>"
    let wanted = """
      heading_1 Page
      paragraph Status: Done⏎Due: March 9, 2026
      paragraph Text⏎with break
      todo[x] Done
        bulleted child
          paragraph nested
      todo[ ] Open
      paragraph {→Page%20abc/Rows%20def.csv:Rows}
      divider
      callout icon=🔥 Hot
      """
    try expect(text, wanted) {
      $0.keepsLineBreaks = true
      $0.readsIndentedCode = false
    }
  }

  @Test func shouldReadUnicodeAsItIs() throws {
    try expect("**日本語**と*ä́* 👩‍👩‍👧‍👦 **«тест»**", "paragraph {b:日本語}と{i:ä́} 👩‍👩‍👧‍👦 {b:«тест»}")
    try expect("\u{FEFF}# Marked", "heading_1 Marked")
    try expect("a\0b", "paragraph a\u{FFFD}b")
  }

  @Test func shouldReadNothingFromNothing() throws {
    for text in ["", " ", "\n\n\n", "\u{FEFF}", "\t\n \t"] { #expect(try MarkdownReader.read(text).branches.isEmpty) }
  }

  @Test func shouldRefuseTooMuchAndSayHowMuch() throws {
    var options = MarkdownReader.Options()
    options.limits = MarkupLimits(bytes: 10)
    #expect(throws: FolioError(.markupTooLarge, "The text has 11 bytes; at most 10 are read.")) { try MarkdownReader.read("12345678901", options: options) }
    options.limits = MarkupLimits(blocks: 3)
    #expect { try MarkdownReader.read("a\n\nb\n\nc\n\nd\n\ne", options: options) } throws: { ($0 as? FolioError)?.reason == .markupTooLarge }
  }

  @Test func shouldGiveEveryBlockAnIDFromTheCaller() throws {
    let counter = IDCounter()
    var options = MarkdownReader.Options()
    options.makeID = { counter.next() }
    let ids = FlatBranches(try MarkdownReader.read("a\n\n- b\n  - c\n\n| d |\n|---|\n| e |", options: options).branches).entries.map(\.block.id)
    #expect(ids.count == 6)
    #expect(Set(ids).count == 6)
    #expect(ids.allSatisfy { $0.text.hasPrefix("00000000-") })
  }
}
