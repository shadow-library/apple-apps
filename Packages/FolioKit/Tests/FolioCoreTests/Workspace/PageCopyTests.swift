import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Duplicating pages", TestTimeLimit.standard)
struct PageCopyTests {
  @Test func shouldCopyEverythingInsideAndPointIntoTheCopy() async throws {
    let desk = try TestDesk()
    let bundle = try await desk.workspace.write { moment, transaction in
      let bundle = ContentBundleTests.sample(moment)
      try BundleWriter.write(bundle, at: moment, in: &transaction)
      return bundle
    }
    let original = try #require(bundle.roots.first)
    _ = try await desk.make("After")
    try await desk.pages.addFavorites([original])
    try await desk.pages.setLocked(true, original)
    desk.advance(by: 3600)
    let copy = try await desk.pages.duplicate(original, suffix: " copy")
    #expect(try await desk.outline() == ["Project", " Tasks", " Subpage", "Project copy", " Tasks", " Subpage", "After"])
    let made = try await desk.workspace.read { try $0.bundle(of: [copy]) }
    let page = try #require(made.pages[copy]).page
    #expect(!page.isLocked && page.favorite == nil && page.createdAt == desk.workspace.moment().millis && page.editedAt == page.createdAt)
    #expect(made.pages.count == bundle.pages.count && Set(made.pages.keys).isDisjoint(with: bundle.pages.keys))
    #expect(made.pages[copy]?.tags == bundle.pages[original]?.tags)
    let row = try #require(made.pages.values.first { $0.page.title == "Row" })
    #expect(row.cells.values.contains(.relation([row.page.id])))
    let blocks = try #require(made.pages[copy]).blocks
    #expect(blocks.ordered.compactMap { blocks[$0] }.flatMap(\.text.targets) == [.page(row.page.id)])
    try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store)
  }

  @Test func shouldShowTheCopyBesideTheOriginal() async throws {
    let desk = try TestDesk()
    let parent = try await desk.addPage("Parent", [BlockBranch(Block(.paragraph, "end"))])
    let child = try await desk.pages.createDatabase(DatabaseDraft(title: "Child"), in: .page(parent), inlineAt: BlockPosition(index: 0))
    let copy = try await desk.pages.duplicate(child.page, suffix: "!")
    #expect(try await desk.links(on: parent) == [child.page, copy])
    let body = try await desk.blocks(of: parent)
    let view = try #require(try await desk.workspace.read { try $0.views(of: copy).first }).id
    #expect(body[body.roots[1]]?.attributes.view == view && view != child.view)
    let row = try await desk.pages.createRow(in: child.page, titled: "Row")
    try await desk.pages.duplicate(row, suffix: " 2")
    #expect(try await desk.titles(in: .database(child.page)) == ["Row", "Row 2"])
  }

  @Test func shouldDuplicateSeveralRowsInOneWriteOrNotAtAll() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Tasks")).page
    var rows = [PageID]()
    for title in ["A", "B", "C"] { rows.append(try await desk.pages.createRow(in: database, titled: title)) }
    let copies = try await desk.pages.duplicateRows([rows[1], rows[0], rows[1]], of: database, suffix: " 2")
    #expect(try await desk.titles(in: .database(database)) == ["A", "A 2", "B", "B 2", "B 2", "C"])
    #expect(try await desk.page(copies[1])?.title == "A 2" && Set(copies).count == 3)
    try await desk.pages.trash([rows[2]])
    #expect(await desk.refusal { try await desk.pages.duplicateRows(rows, of: database, suffix: " 3") } == .pageInTrash)
    #expect(try await desk.titles(in: .database(database)).allSatisfy { !$0.hasSuffix("3") }, "all of them or none")
    let page = try await desk.addPage("Page", [])
    #expect(await desk.refusal { try await desk.pages.duplicateRows([page], of: database, suffix: "") } == .databaseNotARow)
    try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store)
  }

  @Test func shouldBringADatabasesTemplatesAndLeaveOutWhatIsInTheTrash() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Database")).page
    _ = try await desk.pages.createRow(in: database, titled: "kept")
    let trashed = try await desk.pages.createRow(in: database, titled: "trashed")
    try await desk.pages.trash([trashed])
    let template = try await desk.workspace.write { moment, transaction in
      let (id, root): (TemplateID, PageID) = (moment.newID(), moment.newID())
      let content = PageContent(
        PageRecord(id: root, createdAt: 0, title: "Content", place: PagePlace(.template(id), rank: .first)), blocks: BlockTree(root, [BlockBranch(Block())]))
      let record = TemplateRecord(
        id: id, variant: .page, root: root, database: database, name: "Entry", recurrence: RecurrenceRule(.daily, start: moment.today), rank: .first)
      try BundleWriter.write(ContentBundle(roots: [root], pages: [root: content], templates: [record]), at: moment, in: &transaction)
      try PageRecord.edit(database, in: &transaction) { $0.layout.defaultTemplate = id }
      return id
    }
    let copy = try await desk.pages.duplicate(database, suffix: " copy")
    let templates = try await desk.workspace.read { try $0.templates() }
    let own = try #require(templates.first { $0.database == copy })
    #expect(templates.count == 2 && own.id != template && own.recurrence?.isPaused == true)
    #expect(try await desk.page(own.root)?.place.container == .template(own.id))
    #expect(try await desk.page(copy)?.layout.defaultTemplate == own.id)
    #expect(try await desk.titles(in: .database(copy)) == ["kept"])
    #expect(await desk.refusal { try await desk.pages.duplicate(own.root, suffix: "") } == .templatePage)
    #expect(await desk.refusal { try await desk.pages.duplicate(.new(), suffix: "") } == .absent)
    #expect(await desk.refusal { try await desk.pages.duplicate(trashed, suffix: "") } == .pageInTrash)
  }
}
