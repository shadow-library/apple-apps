import Testing

@testable import ShadowReading

@Suite("Rich chapter blocks", TestTimeLimit.quick)
struct RichBlockTests {
  private func parse(_ markdown: String, images: Set<String> = []) throws -> [Block] {
    try MarkdownParser(localImageIDs: images).parse(markdown)
  }

  private func text(_ value: String) -> [InlineRun] { value.isEmpty ? [] : [.text(value)] }

  @Test func shouldReadATableWithAlignmentAndInlineFormatting() throws {
    let blocks = try parse("| Stat | Value | Note |\n|:-----|------:|:----:|\n| STR | **12** | *up* |\n| A\\|B | ~~3~~ |\n\nAfter")
    let table = TableBlock(
      alignments: [.leading, .trailing, .center], header: [text("Stat"), text("Value"), text("Note")],
      rows: [[text("STR"), [.strong(text("12"))], [.emphasis(text("up"))]], [text("A|B"), [.strikethrough(text("3"))]]])
    #expect(blocks == [.table(table), .paragraph(text("After"))])
    #expect(table.visibleRows.map(TableBlock.plainText) == ["Stat Value Note", "STR 12 up", "A|B 3"])
  }

  @Test func shouldReadATableWithoutOuterPipesRightAfterAParagraph() throws {
    let blocks = try parse("Status:\nName | Level\n--- | ---\nMara | 3\nShe closed it.")
    #expect(
      blocks == [
        .paragraph(text("Status:")), .table(TableBlock(alignments: [.natural, .natural], header: [text("Name"), text("Level")], rows: [[text("Mara"), text("3")]])),
        .paragraph(text("She closed it.")),
      ])
  }

  @Test func shouldHideABlankTableHeader() throws {
    guard case .table(let table)? = try parse("| | |\n|---|---|\n| HP | 40 |").first else { throw ExpectationFailed() }
    #expect(!table.hasHeader)
    #expect(table.visibleRows.count == 1)
  }

  @Test(arguments: ["a | b\n--- |", "a | b\n- - | -", "| a |\nplain", "a | b"])
  func shouldLeaveSomethingThatIsNotATableAsText(source: String) throws {
    #expect(try !parse(source).contains { if case .table = $0 { true } else { false } })
  }

  @Test func shouldNotReadATableWiderThanTheLimit() throws {
    let columns = BlockParser.maxTableColumns + 1
    let source = String(repeating: "a|", count: columns) + "\n" + String(repeating: "-|", count: columns)
    guard case .paragraph? = try parse(source).first else { throw ExpectationFailed() }
  }

  @Test func shouldReadASystemPanelWithATitleNoticesAndAStatTable() throws {
    let blocks = try parse("```system Status Window\n[Level up!]\n**HP** restored.\n\n| | |\n|---|---|\n| STR | 12 |\n```\nAfter")
    let table = TableBlock(alignments: [.natural, .natural], header: [[], []], rows: [[text("STR"), text("12")]])
    let notice = Block.paragraph([.text("[Level up!]"), .lineBreak, .strong(text("HP")), .text(" restored.")])
    #expect(blocks == [.panel(PanelBlock(kind: .system, title: "Status Window", blocks: [notice, .table(table)])), .paragraph(text("After"))])
    #expect(blocks[0].paragraphTexts == ["Status Window", "[Level up!]\nHP restored.", "STR 12"])
  }

  @Test func shouldReadLettersNotesAndTheKindWithoutCase() throws {
    #expect(
      try parse("```letter\nDear Mara,\nCome home.\n```") == [
        .panel(PanelBlock(kind: .letter, blocks: [.paragraph([.text("Dear Mara,"), .lineBreak, .text("Come home.")])]))
      ])
    #expect(try parse("~~~NOTE Author’s note\nThanks.\n~~~") == [.panel(PanelBlock(kind: .note, title: "Author’s note", blocks: [.paragraph(text("Thanks."))]))])
  }

  @Test func shouldReadChatMessagesWithTheirSenders() throws {
    let blocks = try parse("```chat Guild\nMara: On my *way*.\nhttp://example.com\nTeo: \n(seen 10:42)\n```")
    #expect(
      blocks == [
        .panel(
          PanelBlock(
            kind: .chat, title: "Guild",
            blocks: [
              .paragraph([.strong(text("Mara:")), .text(" "), .text("On my "), .emphasis(text("way")), .text(".")]), .paragraph(text("http://example.com")),
              .paragraph([.strong(text("Teo:"))]), .paragraph(text("(seen 10:42)")),
            ]))
      ])
  }

  @Test func shouldKeepAnUnknownFenceReadableWithItsTitle() throws {
    #expect(try parse("```quest The Lost Key\nFind it.\n```") == [.codeBlock(language: "quest", text: "The Lost Key\nFind it.")])
  }

  @Test func shouldBoundNestedPanels() throws {
    let levels = 40
    let source = (0..<levels).map { String(repeating: "`", count: 3 + levels - $0) + "system" }.joined(separator: "\n") + "\ntext"
    #expect(try parse(source).flatMap(\.paragraphTexts).isEmpty)
  }

  @Test func shouldFindImagesInsidePanelsAndQuotes() throws {
    let blocks = try parse("```letter\n![Map](images/map.png)\n```\n\n> ![Seal](seal)", images: ["map", "seal"])
    #expect(blocks.flatMap(\.images) == [ImageBlock(source: .local(id: "map"), alt: "Map"), ImageBlock(source: .local(id: "seal"), alt: "Seal")])
  }

  @Test func shouldFindAPackageImageByAnyPathToIt() throws {
    let images: Set = ["images/scenes/gale.png", "ab12"]
    for reference in ["images/scenes/gale.png", "../images/scenes/gale.png", "./images/scenes/gale.png", "/images/scenes/gale.png"] {
      #expect(try parse("![Gale](\(reference))", images: images).flatMap(\.images).map(\.source) == [.local(id: "images/scenes/gale.png")])
    }
    #expect(try parse("![x](images/scenes/ab12.png)", images: images).flatMap(\.images).map(\.source) == [.local(id: "ab12")])
    #expect(
      try parse("![x](https://example.com/images/scenes/gale.png)", images: images).flatMap(\.images).map(\.source) == [.remote("https://example.com/images/scenes/gale.png")])
  }

  @Test func shouldReadStrikethroughOnlyFromDoubledTildesAroundWords() throws {
    #expect(try parse("~~gone~~ now") == [.paragraph([.strikethrough(text("gone")), .text(" now")])])
    for drawl in ["Yes~ ~really~", "Heyyy~~! Come on~~", "Bye~~", "a ~~~b~~~"] { #expect(try parse(drawl) == [.paragraph(text(drawl))]) }
  }

  @Test func shouldNestListsByIndentation() throws {
    let blocks = try parse("- Skills\n  1. Parry\n  2. Lunge\n    - fast\n- Gear")
    let lunge = ListItem(text("Lunge"), lists: [ListBlock(isOrdered: false, items: [ListItem(text("fast"))])])
    let skills = ListBlock(isOrdered: true, items: [ListItem(text("Parry")), lunge])
    #expect(blocks == [.list(ListBlock(isOrdered: false, items: [ListItem(text("Skills"), lists: [skills]), ListItem(text("Gear"))]))])
    #expect(blocks[0].paragraphTexts == ["Skills", "Parry", "Lunge", "fast", "Gear"])
  }

  @Test func shouldMoveFootnotesToTheEndAndNumberTheirReferences() throws {
    let blocks = try parse("Dao[^dao] is hard[^missing].\n\n[^dao]: The *way*.\nIt continues.\n\nNext")
    #expect(
      blocks == [
        .paragraph([.text("Dao"), .footnote(number: 1), .text(" is hard[^missing].")]), .paragraph(text("Next")),
        .footnote(FootnoteBlock(number: 1, runs: [.text("The "), .emphasis(text("way")), .text(". It continues.")])),
      ])
    #expect(blocks[0].paragraphTexts == ["Dao is hard[^missing]."])
  }

  @Test func shouldIgnoreFootnoteDefinitionsInsideAFence() throws {
    #expect(try parse("a[^1]\n\n```\n[^1]: no\n```").first == .paragraph(text("a[^1]")))
  }

  @Test func shouldKeepLineBreaksWhenAsked() throws {
    #expect(try MarkdownParser(keepsLineBreaks: true).parse("One\ntwo") == [.paragraph([.text("One"), .lineBreak, .text("two")])])
  }

  @Test func shouldSurviveAHugeTable() throws {
    let source = "a|b\n-|-\n" + String(repeating: "|\n", count: 400_000)
    guard case .table(let table)? = try parse(source).first else { throw ExpectationFailed() }
    #expect(table.rows.count == 400_000)
  }
}
