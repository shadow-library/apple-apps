import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Sidebar, header and recent pages", TestTimeLimit.standard)
struct WorkspaceReadsTests {
  @Test func shouldShowOpenPagesAsLines() async throws {
    let desk = try TestDesk()
    let folder = try await desk.pages.createFolder(titled: "Folder", icon: .emoji("F"))
    let page = try await desk.make("Page", in: .page(folder))
    let inner = try await desk.make("Inner", in: .page(page))
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Database"), in: .page(folder)).page
    let row = try await desk.pages.createRow(in: database, titled: "Row")
    let below = try await desk.make("Below a row", in: .page(row))
    let tree = try await desk.sidebar()
    #expect(tree.count == 4 && tree.roots.map(\.title) == ["Folder"] && tree.children(of: folder).map(\.title) == ["Page", "Database"])
    #expect(tree.lines(open: []).map(\.isOpen) == [false] && tree.lines(open: []).map(\.hasChildren) == [true])
    #expect(tree.lines(open: [folder, page, database]).map { "\($0.depth)\($0.page.title)" } == ["0Folder", "1Page", "2Inner", "1Database"])
    #expect(tree.ancestors(of: inner) == [folder, page] && tree[inner]?.title == "Inner")
    #expect(tree[row] == nil && tree[below] == nil && !tree.hasChildren(database))
    #expect(!tree.accepts([folder], into: database) && !tree.accepts([folder], into: page) && tree.accepts([page], into: database) && !tree.accepts([database], into: database))
    #expect(try await desk.header(below)?.path.map(\.title) == ["Folder", "Database", "Row"])
    #expect(try await desk.header(.new()) == nil)
  }

  @Test func shouldObserveTheSidebar() async throws {
    let desk = try TestDesk()
    var updates = desk.workspace.observe(SidebarTree.kinds) { try SidebarTree.load(in: $0) }.makeAsyncIterator()
    #expect(try await updates.next()?.isEmpty == true)
    _ = try await desk.make("Page")
    #expect(try await updates.next()?.roots.map(\.title) == ["Page"])
  }

  @Test func shouldListOpenedAndEditedPages() async throws {
    let desk = try TestDesk()
    let recent = RecentPages(desk.workspace)
    let (a, b) = (try await desk.make("a"), try await desk.make("b"))
    let inner = try await desk.make("inner", in: .page(a))
    _ = try await desk.pages.createFolder(titled: "Folder")
    func opened() async throws -> [String] { try await desk.workspace.read { try RecentPages.opened(in: $0) }.map(\.page.title) }
    #expect(try await opened().isEmpty)
    for page in [a, inner, b, a, .new()] {
      desk.advance(by: 60)
      try await recent.noteOpened(page)
    }
    #expect(try await opened() == ["a", "b", "inner"])
    var updates = recent.observeOpened(limit: 2).makeAsyncIterator()
    #expect(try await updates.next()?.map(\.page.title) == ["a", "b"])
    desk.advance(by: 60)
    try await recent.noteOpened(inner)
    let latest = try await updates.next()
    #expect(latest?.map(\.page.title) == ["inner", "a"] && latest?.first?.path.map(\.title) == ["a"])
    try await desk.pages.trash([a])
    #expect(try await opened() == ["b"])
    desk.advance(by: 3600)
    try await desk.pages.rename(b, to: "B")
    _ = try await desk.make("new")
    #expect(try await Set(desk.workspace.read { try RecentPages.edited(limit: 2, in: $0) }.map(\.page.title)) == ["B", "new"])
    #expect(try await desk.workspace.read { try RecentPages.edited(limit: 0, in: $0) }.isEmpty)
    try await recent.clear()
    #expect(try await opened().isEmpty)
  }

  @Test func shouldObserveOpenedPagesBeforeAnyWas() async throws {
    let desk = try TestDesk()
    let page = try await desk.make("Page")
    let recent = RecentPages(desk.workspace)
    var updates = recent.observeOpened().makeAsyncIterator()
    #expect(try await updates.next()?.isEmpty == true)
    try await recent.noteOpened(page)
    #expect(try await updates.next()?.map(\.page.title) == ["Page"])
    try await desk.pages.rename(page, to: "Renamed")
    #expect(try await updates.next()?.map(\.page.title) == ["Renamed"])
  }

  @Test func shouldKeepOnlyTheLastPagesOpened() async throws {
    let desk = try TestDesk()
    try await desk.fill(pages: RecentTable.maximumCount + 20, blocksEach: 0)
    try await desk.workspace.write { _, transaction in
      for index in 0..<(RecentTable.maximumCount + 20) { try RecentTable.note(TestDesk.page(index), at: Int64(index), in: transaction.database) }
    }
    let times = try await desk.workspace.read { try RecentTable.times(in: $0) }
    #expect(times.count == RecentTable.maximumCount && times.values.min() == 20)
  }

  @Test func shouldCountWhatIsThere() async throws {
    let desk = try TestDesk()
    let picture = try await desk.workspace.addFile(Data("picture".utf8), name: "a.png", type: "public.png")
    let paper = try await desk.workspace.addFile(Data("a longer paper".utf8), name: "b.pdf", type: "com.adobe.pdf")
    var image = BlockAttributes()
    image.file = picture
    let blocks = [BlockBranch(Block(.image, attributes: image)), BlockBranch(Block(.image, attributes: image)), BlockBranch(Block(.paragraph, "\"blob\""))]
    let page = try await desk.pages.createPage(PageDraft(title: "Page", cover: .image(picture, offset: 500), blocks: blocks)).page
    let gone = try await desk.pages.createPage(PageDraft(title: "Gone", blocks: [BlockBranch(Block(.divider))]), in: .page(page)).page
    _ = try await desk.pages.createFolder(titled: "Folder")
    let database = try await desk.pages.createDatabase().page
    let property = try await desk.workspace.write { moment, transaction in
      let property = PropertyRecord(id: moment.newID(), database: database, name: "Files", type: .files, rank: .first)
      try property.create(in: &transaction)
      return property.id
    }
    _ = try await desk.pages.createRow(in: database, cells: [property: .files([paper, picture])])
    try await desk.tags.create("tag")
    try await desk.pages.trash([gone])
    let statistics = try await desk.workspace.read { try WorkspaceStatistics.load(in: $0) }
    #expect(statistics.pages == 1 && statistics.folders == 1 && statistics.databases == 1 && statistics.rows == 1 && statistics.trashed == 1)
    #expect(statistics.blocks == 3 && statistics.tags == 1)
    #expect(statistics.attachments == 2 && statistics.attachmentBytes == 21)
  }
}
