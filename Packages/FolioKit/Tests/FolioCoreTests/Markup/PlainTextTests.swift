import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Plain text", TestTimeLimit.quick)
struct PlainTextTests {
  private func check(_ text: String, _ wanted: String, lists: Bool = true, _ location: SourceLocation = #_sourceLocation) throws {
    var options = PlainTextReader.Options()
    options.readsLists = lists
    expect(outline(try PlainTextReader.read(text, options: options)), is: wanted, location)
  }

  @Test func shouldMakeAParagraphOfEachLine() throws {
    try check("One\nTwo  \r\n\r\n\n  Three # *not* styled\u{2028}still three", "paragraph One\nparagraph Two\nparagraph   Three # *not* styled⏎still three")
    for empty in ["", "\n \n\t", "\u{FEFF}"] { try check(empty, "") }
  }

  @Test func shouldFindListsAndCheckBoxes() throws {
    try check(
      "- a\n* b\n• c\n\t◦ d\n\t\t▪ e\n– f\n•\tg\no\tWord's\nones\n-5 degrees\n—no list\n-",
      """
      bulleted a
      bulleted b
      bulleted c
        bulleted d
          bulleted e
      bulleted f
      bulleted g
      bulleted Word's
      paragraph ones
      paragraph -5 degrees
      paragraph —no list
      paragraph -
      """)
    try check("[ ] a\n[x] b\n- [X] c\n☐ d\n☑ e\n  ☑️ f\n[] g\n[y] h", "todo[ ] a\ntodo[x] b\ntodo[x] c\ntodo[ ] d\ntodo[x] e\n  todo[x] f\ntodo[ ] g\nparagraph [y] h")
  }

  @Test func shouldTakeNumbersForAListOnlyWhenTheyCount() throws {
    try check(
      "1. a\n2. b\n   1) deep\n   2) deeper\n3. c\n5. no\n\n2026. A year\n3. alone",
      "numbered a\nnumbered b\n  numbered deep\n  numbered deeper\nnumbered c\nparagraph 5. no\nparagraph 2026. A year\nparagraph 3. alone")
    try check("1. a\ntext\n2. b", "numbered a\nparagraph text\nparagraph 2. b")
    try check("1.5 liters\n1.no", "paragraph 1.5 liters\nparagraph 1.no")
  }

  @Test func shouldKeepWhatBelongsToAnItemInIt() throws {
    try check("- a\n  goes on\n\n  a paragraph\n\n  - b\nout", "bulleted a⏎goes on\n  paragraph a paragraph\n  bulleted b\nparagraph out")
  }

  @Test func shouldLeaveEverythingWhenNotAsked() throws { try check("- a\n  1. b\n---", "paragraph - a\nparagraph   1. b\nparagraph ---", lists: false) }

  @Test func shouldReadALineOfDashes() throws { try check("a\n---\nb\n--", "paragraph a\ndivider\nparagraph b\nparagraph --") }

  @Test func shouldRefuseTooManyLines() {
    var options = PlainTextReader.Options()
    options.limits = MarkupLimits(blocks: 3)
    #expect { try PlainTextReader.read("a\nb\nc\nd", options: options) } throws: { ($0 as? FolioError)?.reason == .markupTooLarge }
  }

  @Test func shouldWriteTextThatReadsWell() {
    var options = PlainTextWriter.Options()
    options.links = MarkupWorld.links
    let wanted = """
      Trip to Rome

      Pack light, see the list (Other%20Page.md) and the site (https://rome.example).

      • Shirts
        • White

        Not the blue ones

      • Shoes
      1. Fly
      2. Sleep
      [x] Passport
      [ ] Money

      Addresses

        Via Appia 1

      All roads
      lead there

      💡 Book early

      let rome = 1

      print(rome)

      ---

      The Forum (files/forum%201.png)

      ticket.pdf (files/ticket.pdf)

      Map (https://rome.example/map)

      Other Page.md

      Day\tPlan
      1\tForum | Palatine

      Left

      Right

      """
    expect(PlainTextWriter.text(of: SamplePage.branches, options: options), is: wanted)
    options.showsAddresses = false
    #expect(PlainTextWriter.text(of: SamplePage.branches, options: options).contains("see the list and the site.\n"))
  }

  @Test func shouldNotRepeatAnAddressThatIsTheWords() {
    let words =
      SamplePage.text("https://a.example", [], .url("https://a.example")) + SamplePage.text(" me@a.example", [], nil)
      + SamplePage.text("x@a.example", .bold, .url("mailto:x@a.example"))
    #expect(PlainTextWriter.text(of: words) == "https://a.example me@a.examplex@a.example")
    let split = SamplePage.text("two ", [], .url("https://a.example")) + SamplePage.text("styles", .bold, .url("https://a.example"))
    #expect(PlainTextWriter.text(of: split) == "two styles (https://a.example)")
  }

  @Test func shouldReadTheListsItWrote() throws {
    try forAll(iterations: 300) { generator in
      func items(_ depth: Int) -> [BlockBranch] {
        (0..<generator.int(in: 1...4)).map { _ in
          let words = (0..<generator.int(in: 1...3)).map { _ in generator.pick(from: ["word", "日本語", "a.b", "(x)", "👍🏽"]) }.joined(separator: " ")
          let block = Block(generator.pick(from: [.bulleted, .numbered, .todo]), RichText(words + (generator.chance(0.2) ? "\nnext" : "")), isChecked: false)
          return BlockBranch(block, depth < 4 && generator.chance(0.4) ? items(depth + 1) : [])
        }
      }
      let branches = items(0)
      let text = PlainTextWriter.text(of: branches)
      if let mismatch = OutlineMismatch(branches, try PlainTextReader.read(text), text) { throw mismatch }
    }
  }
}
