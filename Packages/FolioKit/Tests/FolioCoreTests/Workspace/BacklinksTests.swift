import Foundation
import Testing

@testable import FolioCore

@Suite("Backlinks", TestTimeLimit.standard)
struct BacklinksTests {
  private static func load(_ desk: TestDesk, _ page: PageID) async throws -> Backlinks { try await desk.workspace.read { try Backlinks.load(to: page, in: $0) } }

  private static func mention(_ page: PageID, _ before: String = "see ", _ label: String = "Target") -> BlockBranch {
    BlockBranch(Block(.paragraph, RichText([InlineSpan(before), InlineSpan(label, InlineStyle(target: .page(page))), InlineSpan(" there")])))
  }

  @Test func shouldGroupLinksByPageWithTheWordsAround() async throws {
    let desk = try TestDesk()
    let target = try await desk.make("Target")
    let source = try await desk.addPage("Source", [Self.mention(target), Self.mention(target, "and again "), BlockBranch(Block(.paragraph, "nothing"))])
    desk.advance(by: 60)
    let parent = try await desk.addPage("Parent", [BlockBranch(PageLinks.block(showing: target, variant: .known(.page), id: .new()))], in: .page(source))
    try await desk.edit(target) { $0.insert([Self.mention(target)], at: BlockPosition(index: 0)) }
    let links = try await Self.load(desk, target)
    #expect(links.pageCount == 2 && links.groups.map(\.page.title) == ["Parent", "Source"], "a page's links to itself do not count")
    #expect(links.groups[0].path.map(\.title) == ["Source"] && links.groups[0].links.map(\.kinds) == [[.embed]] && links.groups[0].links[0].snippet == nil)
    let body = try await desk.blocks(of: source)
    #expect(Set(links.groups[1].links.map(\.place)) == Set(body.roots.prefix(2).map { .block($0) }))
    let snippet = try #require(links.groups[1].links.first { $0.place == .block(body.roots[0]) }?.snippet)
    #expect(snippet.text == "see Target there" && snippet.matches == [4..<10])
    #expect(try await desk.workspace.read { try Backlinks.load(to: target, limit: 1, in: $0) }.groups.map(\.page.title) == ["Parent"])
    try await desk.pages.trash([parent])
    #expect(try await Self.load(desk, target).groups.map(\.page.title) == ["Source"])
    #expect(try await Self.load(desk, .new()) == Backlinks(groups: [], pageCount: 0))
  }

  @Test func shouldNameTheColumnOfARelation() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Tasks")).page
    let (relation, notes) = try await desk.workspace.write { moment, transaction in
      let ranks = Rank.between(nil, nil, count: 2) ?? []
      let relation = PropertyRecord(id: moment.newID(), database: database, name: "Blocks", type: .relation, rank: ranks[0])
      let notes = PropertyRecord(id: moment.newID(), database: database, name: "Notes", type: .text, rank: ranks[1])
      try relation.create(in: &transaction)
      try notes.create(in: &transaction)
      return (relation.id, notes.id)
    }
    let target = try await desk.pages.createRow(in: database, titled: "Target")
    let text = RichText([InlineSpan("like "), InlineSpan("Target", InlineStyle(target: .page(target)))])
    _ = try await desk.pages.createRow(in: database, titled: "Row", cells: [relation: .relation([target]), notes: .text(text)])
    let links = try #require(try await Self.load(desk, target).groups.first?.links)
    #expect(links.count == 2)
    #expect(links.first { $0.place == .cell(relation, name: "Blocks") }.map { $0.kinds == [.relation] && $0.snippet == nil } == true)
    #expect(links.first { $0.place == .cell(notes, name: "Notes") }?.snippet == TextSnippet("like Target", matches: [5..<11]))
    try await desk.workspace.write { _, transaction in try PropertyRecord.remove(relation, in: &transaction) }
    #expect(try await Self.load(desk, target).groups.first?.links.map(\.kinds) == [[.mention]])
    try await desk.workspace.write { _, transaction in try PropertyRecord.remove(notes, in: &transaction) }
    #expect(try await Self.load(desk, target).pageCount == 0)
  }

  @Test func shouldFindLinksToADatabaseAndToAnEmptyFolder() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Tasks")).page
    let folder = try await desk.pages.createFolder(titled: "Archive")
    let shown = BlockBranch(PageLinks.block(showing: database, variant: .known(.database), id: .new()))
    let source = try await desk.addPage("Source", [shown, Self.mention(database, "see ", "Tasks"), Self.mention(folder, "in ", "Archive")])
    let row = try await desk.pages.createRow(in: database, titled: "Row")
    try await desk.edit(row) { $0.insert([Self.mention(database)], at: BlockPosition(index: 0)) }
    let links = try await Self.load(desk, database)
    #expect(links.pageCount == 2 && Set(links.groups.map(\.id)) == [source, row], "a row is a page of its own")
    #expect(links.groups.first { $0.id == source }.map { Set($0.links.flatMap(\.kinds)) } == [.embed, .mention])
    #expect(try await Self.load(desk, folder).groups.map(\.links).map { $0.compactMap(\.snippet?.text) } == [["in Archive there"]])
  }

  @Test func shouldFindTheTitleWhereNoLinkIs() async throws {
    let desk = try TestDesk()
    let target = try await desk.addPage("Red Panda", [BlockBranch(Block(.paragraph, "A red panda is red"))])
    let source = try await desk.addPage(
      "Animals", [BlockBranch(Block(.paragraph, "The RED PANDA sleeps")), Self.mention(target, "the red panda, or ", "Red Panda"), BlockBranch(Block(.paragraph, "red pandas"))])
    let trashed = try await desk.addPage("Trashed", [BlockBranch(Block(.paragraph, "red panda"))])
    try await desk.pages.trash([trashed])
    let groups = try await desk.workspace.read { try Backlinks.unlinkedMentions(of: target, in: $0) }
    #expect(groups.map(\.id) == [source])
    #expect(groups.first?.links.map(\.snippet) == [TextSnippet("The RED PANDA sleeps", matches: [4..<13])])
    let short = try await desk.addPage("It")
    #expect(try await desk.workspace.read { try Backlinks.unlinkedMentions(of: short, in: $0) }.isEmpty)
    let odd = try await desk.addPage("\"(NEAR) OR *")
    #expect(try await desk.workspace.read { try Backlinks.unlinkedMentions(of: odd, in: $0) }.isEmpty)
  }

  @Test func shouldTellWhatLinksShowNow() async throws {
    let desk = try TestDesk()
    let (live, trashed, gone) = (try await desk.make("Live"), try await desk.make("Trashed"), PageID.new())
    let page = try await desk.addPage("Page", [Self.mention(live), Self.mention(trashed), Self.mention(gone), Self.mention(live)])
    try await desk.pages.rename(live, to: "Renamed")
    try await desk.pages.trash([trashed])
    let references = try await desk.workspace.read { try PageReferences.load(from: page, in: $0) }
    #expect(references.all.count == 3)
    #expect(references[live]?.page?.title == "Renamed" && references[live]?.standing == .live && references[live]?.kinds == [.mention])
    #expect(references[trashed]?.standing.isTrashed == true)
    #expect(references[gone]?.page == nil && references[gone]?.standing == .absent)
    #expect(try await desk.workspace.read { try PageReferences.load([live, live], in: $0) }.all.map(\.id) == [live])
  }
}
