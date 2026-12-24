import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Merge a changed page", TestTimeLimit.property)
struct BlockMergeTests {
  /// Blocks, and what reading their file gives.
  private struct Page {
    let own: [BlockBranch]
    let told: [BlockBranch]

    init(_ own: [BlockBranch]) throws {
      self.own = own
      told = try Self.read(Self.write(own))
    }

    static func read(_ text: String) throws -> [BlockBranch] {
      var options = MarkdownReader.Options()
      options.resolver = MarkupWorld.resolver
      return try MarkdownReader.read(text, options: options).branches
    }

    static func write(_ branches: [BlockBranch]) -> String {
      var options = MarkdownWriter.Options()
      options.links = MarkupWorld.links
      return MarkdownWriter.text(of: branches, options: options)
    }

    func merged(_ now: [BlockBranch]) -> (blocks: [BlockBranch], merge: BlockMerge) {
      var merge = BlockMerge(isPage: { _ in true }, isTemplate: { _ in true })
      return (merge.merged(own, told: told, now: now), merge)
    }
  }

  private static func text(_ spans: InlineSpan...) -> BlockBranch { BlockBranch(Block(.paragraph, RichText(spans))) }

  @Test(arguments: 0..<400) func shouldKeepAPageItsFileStillSays(seed: UInt64) throws {
    var trees = RandomTrees(SeededGenerator(seed: seed), .html)
    let page = try Page(trees.branches())
    let (blocks, merge) = page.merged(try Page.read(Page.write(page.own)))
    #expect(merge.lost == 0)
    if let mismatch = OutlineMismatch(page.own, blocks, Page.write(page.own)) { throw mismatch }
    #expect(blocks == page.own)
  }

  /// The words of the file win: written again, the page says what the file does.
  @Test(arguments: 0..<400) func shouldSayWhatTheFileSaysNow(seed: UInt64) throws {
    var generator = SeededGenerator(seed: seed)
    var trees = RandomTrees(SeededGenerator(seed: generator.next()), .html)
    let page = try Page(trees.branches())
    var now = page.told
    for _ in 0..<generator.int(in: 1...4) { now = Self.edited(now, using: &generator) }
    // Only what a file can say is compared.
    now = try Page.read(Page.write(now))
    let (blocks, _) = page.merged(now)
    let (wanted, found) = (Page.write(now), Page.write(blocks))
    #expect(try Page.read(found).map { $0.comparable() } == Page.read(wanted).map { $0.comparable() }, "\(wanted)\nis\n\(found)")
  }

  @Test(arguments: 0..<200) func shouldKeepEveryBlockButTheOneThatWasChanged(seed: UInt64) throws {
    var generator = SeededGenerator(seed: seed)
    var trees = RandomTrees(SeededGenerator(seed: generator.next()), .html)
    var own = trees.branches()
    for index in own.indices where own[index].block.type == .paragraph { own[index].block.text = RichText("Nr. \(index) ") + own[index].block.text }
    let page = try Page(own)
    guard page.told.count == own.count, let place = own.indices.filter({ own[$0].block.type == .paragraph }).randomElement(using: &generator) else { return }
    var now = page.told
    now[place].block.text = RichText("Changed ") + now[place].block.text
    let (blocks, _) = page.merged(now)
    try #require(blocks.count == own.count)
    for index in own.indices where index != place { #expect(blocks[index] == own[index]) }
    #expect(blocks[place].block.id == own[place].block.id)
    #expect(blocks[place].block.text.plain.hasPrefix("Changed Nr."))
    #expect(blocks[place].children == own[place].children)
  }

  private static func edited(_ branches: [BlockBranch], using generator: inout SeededGenerator) -> [BlockBranch] {
    guard !branches.isEmpty else { return [BlockBranch(.text(.paragraph, "New"))] }
    var branches = branches
    let index = generator.int(in: 0...(branches.count - 1))
    if !branches[index].children.isEmpty, branches[index].block.type != .table, branches[index].block.type != .columns, generator.chance(0.5) {
      branches[index].children = edited(branches[index].children, using: &generator)
      return branches
    }
    switch generator.int(in: 0...5) {
    case 0: branches.remove(at: index)
    case 1: branches.insert(BlockBranch(.text(.paragraph, "New words")), at: index)
    case 2: branches.swapAt(index, generator.int(in: 0...(branches.count - 1)))
    case 3: branches[index].block.isChecked.toggle()
    default:
      guard branches[index].block.type.known?.hasText ?? false else { break }
      let text = branches[index].block.text
      let place = generator.int(in: 0...text.length)
      branches[index].block.text = text.slice(0..<place) + RichText(generator.pick(from: ["more", " and ", "x"])) + text.slice(place..<text.length)
    }
    return branches
  }

  @Test func shouldKeepColorsAroundWordsThatWereChanged() throws {
    let red = InlineStyle(color: .red)
    let page = try Page([
      Self.text(InlineSpan("One two "), InlineSpan("three four", red), InlineSpan(" five "), InlineSpan("9 March", InlineStyle(target: .date(DateValue(DatabaseDay.today)))))
    ])
    var now = page.told
    func merged(_ words: String, _ others: String) throws -> [InlineSpan] {
      now = try Page.read(Page.write(page.own).replacing(words, with: others))
      return page.merged(now).blocks[0].block.text.spans
    }
    #expect(try merged("two", "2").map(\.text).prefix(2) == ["One 2 ", "three four"])
    #expect(try merged("three", "3").prefix(3).map(\.style.color) == [nil, .red, nil])
    #expect(try merged(" five", ", 5").last?.style.target == .date(DateValue(DatabaseDay.today)))
    #expect(try merged("One two three four five", "Six").map(\.text).first == "Six ")
  }

  @Test func shouldKeepTheLooksOfATableThatWasChanged() throws {
    let row = { (cells: [String: RichText]) in BlockBranch(.with(.tableRow) { $0.cells = cells }) }
    let own = BlockBranch(
      .with(.table) { ($0.tableColumns, $0.hasHeaderRow, $0.hasHeaderColumn) = ([TableColumn(id: "p", width: 90), TableColumn(id: "q", width: 200)], true, true) },
      [
        row(["p": RichText("Name"), "q": RichText("Cost")]), row(["p": RichText("Tea", InlineStyle(color: .green)), "q": RichText("2")]),
        row(["p": RichText("Milk"), "q": RichText("1")]),
      ])
    let page = try Page([own])
    // A cell, a line more, and a column between the others.
    let now = try Page.read("| Name | Shop | Cost |\n| --- | --- | --- |\n| Tea | A | 3 |\n| Bread | B | 4 |\n| Milk | A | 1 |\n")
    let table = page.merged(now).blocks[0]
    #expect(table.block.id == own.block.id && table.block.attributes.hasHeaderColumn)
    let columns = table.block.attributes.tableColumns
    #expect(columns.map(\.width) == [90, nil, 200])
    #expect(
      table.children.map { line in columns.map { line.block.attributes.cells[$0.id]?.plain ?? "" } } == [
        ["Name", "Shop", "Cost"], ["Tea", "A", "3"], ["Bread", "B", "4"], ["Milk", "A", "1"],
      ])
    #expect(table.children[1].block.attributes.cells["p"]?.spans.first?.style.color == .green)
  }

  /// A picture that was not there when the file was written stands in it as words, and a block that was one before still knows which.
  @Test func shouldKeepPicturesThatAreInNoFile() throws {
    let (gone, before) = (
      FileReference(blob: .random(), name: "Gone.png", type: "public.png", bytes: 1), FileReference(blob: .random(), name: "Old.png", type: "public.png", bytes: 1)
    )
    let own: [BlockBranch] = [
      BlockBranch(.with(.image) { $0.file = gone }), BlockBranch(.with(.file) { ($0.file, $0.caption) = (gone, RichText("The report")) }),
      BlockBranch(.with(.image) { $0.file = FileReference(blob: gone.blob, name: "", type: "public.png", bytes: 1) }),
      BlockBranch(.with(.paragraph, RichText("Words")) { $0.file = before }), BlockBranch(.with(.todo) { $0.file = before }),
    ]
    let told = try Page.read("Gone.png\n\nThe report\n\nWords\n\n- [ ]\n")
    func merged(_ text: String) throws -> (blocks: [BlockBranch], lost: Int) {
      var merge = BlockMerge(isPage: { _ in true }, isTemplate: { _ in true })
      let blocks = merge.merged(own, told: told, now: try Page.read(text))
      return (blocks, merge.lost)
    }
    let more = try merged("Gone.png\n\nThe report\n\nMore words\n\n- [x]\n\nNew\n")
    #expect(more.lost == 0)
    #expect(Array(more.blocks.prefix(3)) == Array(own.prefix(3)))
    #expect(more.blocks.map(\.block.text.plain) == ["", "", "", "More words", "", "New"])
    #expect(more.blocks[3...4].map(\.block.attributes.file) == [before, before])
    // Words in its place take it out, and say so.
    let other = try merged("Something else\n\nThe report\n\nWords\n\n- [ ]\n")
    #expect(other.lost == 1)
    #expect(other.blocks.map(\.block.type.known) == [.paragraph, .file, .image, .paragraph, .todo])
  }

  /// What a view or a synced block shows stands elsewhere, so a change of it here changes nothing there.
  @Test func shouldLeaveWhatIsShownFromElsewhereAsItIs() throws {
    let database = PageID.new()
    let view = BlockBranch(.with(.databaseView) { ($0.page, $0.view) = (database, .new()) })
    let synced = BlockBranch(.with(.synced) { $0.template = TemplateID(.v7()) })
    let own = [BlockBranch(.text(.paragraph, "Before")), view, synced, BlockBranch(.text(.paragraph, "After"))]
    let table = "| Name | Cost |\n| --- | --- |\n| Tea | 2 |\n"
    func page(_ table: String, _ words: String) throws -> [BlockBranch] {
      var branches = try Page.read("Before\n\nLINK\n\n\(table)\n\(words)\n\nAfter\n")
      branches[1].block.text = RichText("Tasks", InlineStyle(target: .page(database)))
      return branches
    }
    let told = try page(table, "Thanks")
    func merged(_ now: [BlockBranch]) -> (blocks: [BlockBranch], merge: BlockMerge) {
      var merge = BlockMerge(isPage: { _ in true }, isTemplate: { _ in true })
      return (merge.merged(own, told: told, now: now), merge)
    }
    let same = merged(try page(table, "Thanks"))
    #expect(same.blocks == own && same.merge.ignored.isEmpty && same.merge.lost == 0)
    let rows = merged(try page(table.replacing("2", with: "3"), "Thanks"))
    #expect(rows.blocks == own && rows.merge.ignored == [database: 1])
    // Words can stay as they are now, without the block that showed them.
    let words = merged(try page(table, "Many thanks"))
    #expect(words.blocks.map(\.block.type.known) == [.paragraph, .databaseView, .paragraph, .paragraph] && words.blocks[2].block.text.plain == "Many thanks")
    #expect(words.merge.lost == 1)
  }
}
