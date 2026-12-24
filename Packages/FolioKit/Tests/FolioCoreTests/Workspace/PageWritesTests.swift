import Foundation
import Testing

@testable import FolioCore

@Suite("PageWrites", TestTimeLimit.standard)
struct PageWritesTests {
  @Test func shouldPutNewPagesWhereAskedFor() async throws {
    let desk = try TestDesk()
    let second = try await desk.make("second")
    _ = try await desk.make("first", at: .first)
    _ = try await desk.make("before", at: .before(second))
    _ = try await desk.make("after", at: .after(second))
    _ = try await desk.make("last", at: .before(.new()))
    #expect(try await desk.outline() == ["first", "before", "second", "after", "last"])
  }

  @Test func shouldMakeAPageWithItsContentAndALinkInItsParent() async throws {
    let desk = try TestDesk()
    let parent = try await desk.pages.createPage(PageDraft(title: "Parent", blocks: [BlockBranch(Block(.paragraph, "one")), BlockBranch(Block(.paragraph, "two"))])).page
    let made = try await desk.pages.createPage(
      PageDraft(title: "Child\nof two lines", icon: .emoji("A"), summary: "about", blocks: [BlockBranch(Block(.heading1, "Hello"))]), in: .page(parent),
      linkedAt: BlockPosition(index: 1))
    let child = try #require(try await desk.page(made.page))
    #expect(child.title == "Child of two lines" && child.icon == .emoji("A") && child.summary == "about")
    #expect(try await desk.blocks(of: made.page).ordered.count == 1)
    let body = try await desk.blocks(of: parent)
    #expect(body.roots.map { body[$0]?.type.known } == [.paragraph, .pageLink, .paragraph])
    #expect(body.roots[1] == made.link)
    let header = try #require(try await desk.header(parent))
    #expect(header.children.map(\.isInBody) == [true])
  }

  @Test func shouldMakeADatabaseWithATableAndColumnsOnlyWhenAskedFor() async throws {
    let desk = try TestDesk()
    let plain = try await desk.pages.createDatabase(DatabaseDraft(title: "Plain"))
    let bare = try await desk.workspace.read { try $0.databaseContent(of: plain.page) }
    #expect(bare.properties.isEmpty && bare.views.map(\.columns) == [[ViewColumn(.title)]] && bare.views.first?.id == plain.view)
    let parent = try await desk.make("Parent")
    let full = try await desk.pages.createDatabase(DatabaseDraft(title: "Tasks", starter: DatabaseDraft.Starter()), in: .page(parent), inlineAt: BlockPosition(index: 0))
    let content = try await desk.workspace.read { try $0.databaseContent(of: full.page) }
    #expect(content.properties.map(\.name) == ["Status", "Date"] && content.options.map(\.group) == [.todo, .active, .done])
    let body = try await desk.blocks(of: parent)
    let block = try #require(full.link.flatMap { body[$0] })
    #expect(block.type == .databaseView && block.attributes.page == full.page && block.attributes.view == full.view)
  }

  @Test func shouldMakeARowWithTheValuesTheDatabaseHasRoomFor() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(starter: DatabaseDraft.Starter())).page
    let date = try #require(try await desk.workspace.read { try $0.properties(of: database).last })
    let value = CellValue.date(DateValue(CivilDate(dayNumber: 20_000)))
    let row = try await desk.pages.createRow(in: database, titled: "Row", cells: [date.id: value, .new(): .checkbox(true)])
    #expect(try await desk.workspace.read { try $0.cells(of: row) } == [date.id: value])
    #expect(try await desk.page(row)?.place.container == .database(database))
    let other = try await desk.make("Page", in: .page(database))
    #expect(try await desk.page(other)?.place.container == .database(database), "a page made in a database is a row, however the database is named")
    #expect(try await desk.outline() == [""], "rows are not in the tree")
  }

  @Test func shouldRefuseWhatCannotBeThere() async throws {
    let desk = try TestDesk()
    let page = try await desk.make("Page")
    let folder = try await desk.pages.createFolder(titled: "Folder")
    let database = try await desk.pages.createDatabase().page
    let gone = PageID.new()
    #expect(await desk.refusal { try await desk.pages.createFolder(titled: "x", in: .page(page)) } == .folderPlace)
    #expect(await desk.refusal { try await desk.pages.createFolder(titled: "x", in: .database(database)) } == .folderPlace)
    #expect(await desk.refusal { try await desk.pages.createDatabase(in: .database(database)) } == .rowVariant)
    #expect(await desk.refusal { try await desk.pages.createPage(in: .page(gone)) } == .targetAbsent)
    #expect(await desk.refusal { try await desk.pages.createPage(in: .page(folder), linkedAt: BlockPosition(index: 0)) } == .noBody)
    #expect(await desk.refusal { try await desk.pages.createPage(in: .template(.new())) } == .templatePage)
    #expect(await desk.refusal { try await desk.pages.createRow(in: page) } == .notADatabase)
    #expect(await desk.refusal { try await desk.pages.rename(gone, to: "x") } == .absent)
    try await desk.pages.trash([folder])
    #expect(await desk.refusal { try await desk.pages.createPage(in: .page(folder)) } == .targetInTrash)
    #expect(try await desk.outline() == ["Page", ""])
  }

  @Test func shouldKeepALockedPageAsItIs() async throws {
    let desk = try TestDesk()
    let (page, other) = (try await desk.make("Page"), try await desk.make("Other"))
    try await desk.pages.setLocked(true, page)
    #expect(await desk.refusal { try await desk.pages.rename(page, to: "x") } == .pageLocked)
    #expect(await desk.refusal { try await desk.pages.setIcon(nil, of: page) } == .pageLocked)
    #expect(await desk.refusal { try await desk.pages.move([page], to: .page(other)) } == .pageLocked)
    #expect(await desk.refusal { try await desk.pages.createPage(in: .page(page), linkedAt: BlockPosition(index: 0)) } == .pageLocked)
    try await desk.pages.setLayout(of: page) { $0.font = .serif }
    try await desk.pages.move([page], to: .workspace, at: .last)
    #expect(try await desk.outline() == ["Other", "Page"], "its place among its siblings is not part of it")
    try await desk.pages.setLocked(false, page)
    try await desk.pages.rename(page, to: "Renamed")
    #expect(try await desk.page(page)?.title == "Renamed")
  }

  @Test func shouldWriteNothingForAnEditThatChangesNothing() async throws {
    let desk = try TestDesk()
    let page = try await desk.make("Page")
    let before = try await desk.changeCount()
    desk.advance(by: 3600)
    try await desk.pages.rename(page, to: "Page")
    try await desk.pages.setLocked(false, page)
    try await desk.pages.move([page], to: .workspace, at: .last)
    #expect(try await desk.changeCount() == before)
  }

  @Test func shouldKeepFavouritesInTheirOwnOrder() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Database")).page
    let row = try await desk.pages.createRow(in: database, titled: "Row")
    let (a, b) = (try await desk.make("a"), try await desk.make("b"))
    func titles() async throws -> [String] { try await desk.sidebar().favorites.map(\.title) }
    try await desk.pages.addFavorites([a, b])
    try await desk.pages.addFavorites([row], at: .first)
    #expect(try await titles() == ["Row", "a", "b"])
    try await desk.pages.addFavorites([b], at: .before(a))
    #expect(try await titles() == ["Row", "b", "a"])
    let before = try await desk.changeCount()
    try await desk.pages.addFavorites([a], at: .last)
    #expect(try await desk.changeCount() == before)
    try await desk.pages.trash([database])
    #expect(try await titles() == ["b", "a"], "a row goes to the trash with its database")
    try await desk.pages.restore([database])
    try await desk.pages.removeFavorites([a])
    #expect(try await titles() == ["Row", "b"])
  }

  @Test func shouldKeepSettingsWithinWhatTheyCanBe() async throws {
    let desk = try TestDesk()
    let settings = WorkspaceSettings(desk.workspace)
    try await settings.update { settings in
      settings.name = " My\nspace "
      settings.weekStart = 9
      settings.trashDays = -4
    }
    let stored = try await settings.current()
    #expect(stored.name == "My space" && stored.weekStart == nil && stored.trashDays == 0)
    let before = try await desk.changeCount()
    try await settings.update { $0.name = "My space" }
    #expect(try await desk.changeCount() == before)
  }
}
