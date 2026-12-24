import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Trash", TestTimeLimit.standard)
struct PageTrashTests {
  private static func list(_ desk: TestDesk) async throws -> TrashList { try await desk.workspace.read { try TrashList.load(in: $0) } }

  /// Every record of the store that is not purged, by kind.
  private static func records(_ desk: TestDesk) async throws -> [EntityRef] {
    try await desk.workspace.store.read { transaction in
      try FolioKind.allCases.flatMap { kind in
        try transaction.states(ofKind: kind.entityKind).compactMap { entry in if case .purged = entry.state { nil } else { entry.ref } }
      }
    }
  }

  @Test func shouldTakePagesOutAndBackWithWhatIsInside() async throws {
    let desk = try TestDesk()
    let a = try await desk.pages.createPage(PageDraft(title: "a")).page
    let b = try await desk.pages.createPage(PageDraft(title: "b"), in: .page(a), linkedAt: BlockPosition(index: 0)).page
    _ = try await desk.make("c", in: .page(b))
    _ = try await desk.make("d")
    #expect(try await desk.pages.trash([b, a]) == [a])
    #expect(try await desk.outline() == ["d"])
    let list = try await Self.list(desk)
    #expect(list.items.map(\.page.title) == ["a"] && list.items[0].insideCount == 2 && list.items[0].hasHome)
    #expect(list.items[0].expiresAt == list.items[0].trashedAt + 30 * 86_400_000)
    let header = try #require(try await desk.header(b))
    #expect(header.standing == .trashed(through: a) && header.trashedWith?.title == "a" && !header.isEditable)
    #expect(try await desk.workspace.read { try PageReferences.load(from: a, in: $0) }[b]?.standing == .trashed(through: a))
    #expect(try await desk.pages.trash([b]).isEmpty, "it is there already")
    #expect(try await desk.pages.restore([a]) == RestoredPages(pages: [a], movedToTop: []))
    #expect(try await desk.outline() == ["a", " b", "  c", "d"])
    #expect(try await desk.links(on: a) == [b])
  }

  @Test func shouldPassOverAPageThatSomethingElseWasPutInto() async throws {
    let desk = try TestDesk()
    let made = try await desk.pages.createPage(PageDraft(title: "made")).page
    let inside = try await desk.pages.createPage(PageDraft(title: "inside"), in: .page(made)).page
    let other = try await desk.pages.createPage(PageDraft(title: "other")).page
    let added = try await desk.pages.createPage(PageDraft(title: "added"), in: .page(other)).page
    let gone = PageID(UUID.v7())
    let known: Set = [made, inside, other, gone]
    #expect(try await desk.workspace.read { try $0.everyPage(inside: [made, other, gone]) } == [made, inside, other, added])
    #expect(try await desk.pages.trash([made, other, gone], holdingOnly: known) == [made])
    #expect(try await desk.outline() == ["other", " added"])
    #expect(try await desk.pages.trash([made, gone], holdingOnly: known).isEmpty)
    #expect(try await desk.pages.trash([other], holdingOnly: known.union([added])) == [other])
  }

  @Test func shouldRestoreToTheTopWhenTheParentIsNotThere() async throws {
    let desk = try TestDesk()
    let a = try await desk.make("a")
    let (b, c) = (try await desk.make("b", in: .page(a)), try await desk.make("c", in: .page(a)))
    try await desk.pages.trash([b])
    desk.advance(by: 60)
    try await desk.pages.trash([a])
    let list = try await Self.list(desk)
    #expect(list.items.map(\.page.title) == ["a", "b"] && list.items.map(\.hasHome) == [true, false] && list.items[1].path.map(\.title) == ["a"])
    #expect(try await desk.pages.restore([b]).movedToTop == [b])
    #expect(try await desk.pages.restore([c]).movedToTop == [c], "a page that went along comes back by itself")
    #expect(try await desk.outline() == ["b", "c"])
    try await desk.pages.trash([b])
    try await desk.pages.move([c], to: .workspace, at: .first)
    #expect(try await desk.pages.restore([b, a, .new()]) == RestoredPages(pages: [b, a], movedToTop: []))
    #expect(try await desk.outline() == ["c", "a", "b"])
  }

  @Test func shouldTellAParentInTheTrashFromOneThatIsGone() async throws {
    let desk = try TestDesk()
    let a = try await desk.make("a")
    let b = try await desk.make("b", in: .page(a))
    let c = try await desk.make("c", in: .page(b))
    try await desk.pages.trash([c])
    try await desk.pages.trash([a])
    func home() async throws -> TrashList.Home? { try await Self.list(desk).items.first { $0.id == c }?.home }
    #expect(try await home() == .topWhileParentIsTrashed)
    try await desk.pages.restore([a])
    #expect(try await home() == .itsPlace)
    // As when another device moved it out while this one deleted the page it was in.
    try await desk.workspace.write { _, transaction in try PageRecord.edit(c, in: &transaction) { $0.place = PagePlace(.page(.new()), rank: .first) } }
    #expect(try await home() == .top)
    #expect(try await desk.pages.restore([c]).movedToTop == [c])
  }

  @Test func shouldRestoreAPageTogetherWithTheOneItIsIn() async throws {
    let desk = try TestDesk()
    let a = try await desk.make("a")
    let b = try await desk.make("b", in: .page(a))
    try await desk.pages.trash([b])
    try await desk.pages.trash([a])
    #expect(try await desk.pages.restore([b, a]).movedToTop.isEmpty)
    #expect(try await desk.outline() == ["a", " b"])
  }

  @Test func shouldDeleteEverythingAPageOwnsAndNothingElse() async throws {
    let desk = try TestDesk()
    let bystander = try await desk.pages.createPage(PageDraft(title: "Bystander", blocks: [BlockBranch(Block(.paragraph, "stays"))])).page
    let kept = Set(try await Self.records(desk))
    let file = try await desk.workspace.addFile(Data("picture".utf8), name: "a.png", type: "public.png")
    var picture = BlockAttributes()
    picture.file = file
    let image = Block(.image, attributes: picture)
    let root = try await desk.pages.createPage(PageDraft(title: "Root", blocks: [BlockBranch(Block(.paragraph, "words")), BlockBranch(image)])).page
    try await desk.edit(root) { $0.remove(image.id) }
    let database = try await desk.pages.createDatabase(DatabaseDraft(starter: DatabaseDraft.Starter()), in: .page(root), inlineAt: BlockPosition(index: 0)).page
    let properties = try await desk.workspace.read { try $0.properties(of: database) }
    let row = try await desk.pages.createRow(in: database, cells: [properties[1].id: .date(DateValue(CivilDate(dayNumber: 1)))])
    let sub = try await desk.make("inside a row", in: .page(row))
    let tag = try await desk.tags.create("Tag")
    try await desk.tags.setTags([tag], of: sub)
    try await desk.workspace.write { moment, transaction in
      let (template, removed, content, old): (TemplateID, TemplateID, PageID, PageID) = (moment.newID(), moment.newID(), moment.newID(), moment.newID())
      for (id, page) in [(template, content), (removed, old)] {
        try PageRecord(id: page, createdAt: 0, title: "Template", place: PagePlace(.template(id), rank: .first)).create(in: &transaction)
        try TemplateRecord(id: id, variant: .page, root: page, database: database, name: "Template", rank: .first).create(in: &transaction)
      }
      try TemplateRecord.remove(removed, in: &transaction)
      try PropertyRecord.remove(properties[0].id, in: &transaction)
      try VersionRecord(id: moment.newID(), page: sub, createdAt: 0, reason: .automatic, title: "", digest: "", blockCount: 0, attachments: [], body: .inline(.null))
        .create(in: &transaction)
      try ConflictRecord(id: moment.newID(), page: root, block: image.id, text: "lost", keptAt: 0).create(in: &transaction)
    }
    try await RecentPages(desk.workspace).noteOpened(sub)
    #expect(await desk.refusal { try await desk.pages.deleteForever([root]) } == .pageNotInTrash)
    try await desk.pages.trash([root])
    let deleted = try await desk.pages.deleteForever([root])
    #expect(deleted.pages == 6)
    #expect(Set(try await Self.records(desk)) == kept.union([tag.ref]), "a tag is the workspace's")
    #expect(try await desk.page(bystander)?.title == "Bystander")
    #expect(try await desk.workspace.read { try RecentTable.times(in: $0) }.isEmpty)
    #expect(try await desk.workspace.read { try $0.stubs("").count } == 1)
    try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store)
  }

  @Test func shouldDeleteAPageOfManyBlocksInSeveralWrites() async throws {
    let desk = try TestDesk()
    let page = try await desk.pages.createPage(PageDraft(title: "Long", blocks: (0..<(PagePurge.recordsPerWrite + 50)).map { _ in BlockBranch(Block(.divider)) })).page
    try await desk.pages.trash([page])
    let purge = try await desk.workspace.read { try PagePurge(page, in: $0) }
    let first = try await desk.workspace.write { _, transaction in try purge.step(purge.pages[...], in: &transaction) }
    #expect(first?.records == PagePurge.recordsPerWrite && first?.isDone == false)
    #expect(try await Self.list(desk).items.map(\.id) == [page], "a deletion stopped in the middle leaves the page to be deleted again")
    let rest = try await desk.pages.emptyTrash()
    #expect(rest.records == 51 && rest.pages == 1)
    #expect(try await Self.list(desk).isEmpty)
  }

  @Test func shouldStopDeletingAPageThatIsRestoredMeanwhile() async throws {
    let desk = try TestDesk()
    let (page, other) = (try await desk.make("Page"), try await desk.make("Other"))
    let inner = try await desk.make("Inner", in: .page(page))
    try await desk.pages.trash([page])
    let purge = try await desk.workspace.read { try PagePurge(page, in: $0) }
    #expect(purge.pages == [inner, page])
    try await desk.pages.restore([page])
    #expect(try await desk.workspace.write { _, transaction in try purge.step(purge.pages[...], in: &transaction) } == nil)
    try await desk.pages.move([inner], to: .page(other))
    try await desk.pages.trash([page])
    let step = try await desk.workspace.write { _, transaction in try purge.step(purge.pages[...], in: &transaction) }
    #expect(step?.pages == 1)
    #expect(try await desk.outline() == ["Other", " Inner"], "a page moved out in time stays")
  }

  @Test func shouldDeleteWhatIsInATrashedLoop() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let (a, b) = (try await desk.make("a"), try await desk.make("b"))
    try await desk.send(to: other)
    try await desk.pages.move([a], to: .page(b))
    try await other.pages.move([b], to: .page(a))
    try await desk.exchange(with: other)
    try await desk.pages.trash([a])
    #expect(try await desk.sidebar().isEmpty)
    #expect(try await desk.workspace.read { try PageAncestry(of: [b], in: $0) }.standing(of: b) == .trashed(through: a))
    #expect(try await desk.pages.emptyTrash().pages == 2)
  }

  @Test func shouldExpireWhatIsOldEnough() async throws {
    let desk = try TestDesk()
    let settings = WorkspaceSettings(desk.workspace)
    let (old, new) = (try await desk.make("old"), try await desk.make("new"))
    try await desk.pages.trash([old])
    desk.advance(by: 29 * 86_400)
    try await desk.pages.trash([new])
    #expect(try await desk.pages.expireTrash(by: .trusted) == DeletedPages())
    desk.advance(by: 86_400)
    try await settings.update { $0.trashDays = 0 }
    #expect(try await desk.pages.expireTrash(by: .trusted) == DeletedPages())
    #expect(try await Self.list(desk).items.map(\.expiresAt) == [nil, nil])
    try await settings.update { $0.trashDays = 30 }
    #expect(try await desk.pages.expireTrash(by: .trusted).pages == 1)
    #expect(try await Self.list(desk).items.map(\.page.title) == ["new"])
  }

  @Test func shouldExpireByItsOwnClockOnlyWhatWasOldTheDayBeforeToo() async throws {
    let desk = try TestDesk()
    let page = try await desk.make("Page")
    try await desk.pages.trash([page])
    desk.advance(by: 365 * 86_400)
    #expect(try await desk.pages.expireTrash() == DeletedPages(), "the clock may have jumped ahead")
    desk.advance(by: 3_600)
    #expect(try await desk.pages.expireTrash() == DeletedPages())
    desk.advance(by: -364 * 86_400)
    #expect(try await desk.pages.expireTrash() == DeletedPages())
    desk.advance(by: 30 * 86_400)
    #expect(try await desk.pages.expireTrash() == DeletedPages(), "what a wrong clock said counts for nothing")
    desk.advance(by: 86_400)
    #expect(try await desk.pages.expireTrash().pages == 1)
  }

  @Test func shouldCountBeforehandWhatAShorterStayTakes() async throws {
    let desk = try TestDesk()
    func reach(_ days: Int) async throws -> TrashReach {
      let moment = desk.workspace.moment()
      return try await desk.workspace.read { try TrashReach.load(days: days, at: moment, in: $0) }
    }
    let old = try await desk.make("old")
    let inside = try await desk.make("inside", in: .page(old))
    _ = try await desk.make("deeper", in: .page(inside))
    let new = try await desk.make("new")
    let template = try await desk.templates.create(.page, named: "Notes")
    try await desk.pages.trash([inside])
    try await desk.pages.trash([old])
    desk.advance(by: 2 * 86_400)
    try await desk.templates.delete(template.id)
    desk.advance(by: 4 * 86_400)
    try await desk.pages.trash([new])
    desk.advance(by: 86_400 - 1)
    #expect(try await reach(7).isEmpty, "not before the last second of the seventh day is over")
    desk.advance(by: 1)
    #expect(try await reach(7) == TrashReach(pages: 3, templates: 0), "a page counts once, with everything inside it")
    #expect(try await reach(5) == TrashReach(pages: 3, templates: 1))
    #expect(try await reach(1) == TrashReach(pages: 4, templates: 1))
    #expect(try await reach(0).isEmpty)
    #expect(try await reach(.max).isEmpty)
    try await WorkspaceSettings(desk.workspace).update { $0.trashDays = 5 }
    #expect(try await desk.pages.expireTrash(by: .trusted).pages == 3)
    #expect(try await desk.templates.purgeExpired(by: .trusted) == 1)
    #expect(try await reach(5).isEmpty)
  }

  @Test func shouldKeepAPageForItsDaysWhenTheDeviceThatTrashedItRunsBehind() async throws {
    let (desk, behind) = (try TestDesk(), try TestDesk(seed: 2, start: TestDesk.start - 400 * 86_400))
    let page = try await desk.make("Page")
    desk.advance(by: 90 * 86_400)
    _ = try await desk.make("Another")
    try await desk.send(to: behind)
    try await behind.pages.trash([page])
    try await behind.send(to: desk)
    #expect(try await desk.pages.expireTrash(by: .trusted) == DeletedPages())
    let expires = try #require(try await Self.list(desk).items.first?.expiresAt)
    #expect(expires - desk.workspace.moment().millis > 29 * 86_400_000)
  }

  @Test func shouldKeepTheTrashWhileTheSettingsCannotBeRead() async throws {
    let desk = try TestDesk()
    let page = try await desk.make("Page")
    let template = try await desk.templates.create(.page, named: "Notes")
    try await desk.pages.trash([page])
    try await desk.templates.delete(template.id)
    try await desk.workspace.write { _, transaction in
      try SettingsRecord(trashDays: 0).create(in: &transaction)
      _ = try transaction.set(FolioKey.settings.ref, [SettingsField.name.rawValue: .int(7)])
    }
    desk.advance(by: 90 * 86_400)
    #expect(try await desk.pages.expireTrash(by: .trusted) == DeletedPages())
    #expect(try await desk.templates.purgeExpired(by: .trusted) == 0)
    #expect(try await Self.list(desk).items.map(\.expiresAt) == [nil])
  }

  @Test func shouldKeepAPageAnotherDevicePutIntoOneDeletedForGood() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Database")).page
    try await desk.send(to: other)
    let row = try await other.pages.createRow(in: database, titled: "Row")
    let sub = try await other.make("Sub", in: .page(row))
    try await desk.pages.trash([database])
    try await desk.pages.emptyTrash()
    try await desk.exchange(with: other)
    for device in [desk, other] {
      #expect(try await device.outline() == ["Row", " Sub"])
      #expect(try await device.header(sub)?.path.map(\.title) == ["Row"])
      #expect(try await device.header(row)?.database == nil)
      #expect(try await device.sidebar()[row]?.isRow == true)
    }
    try await desk.pages.duplicate(row, suffix: " copy")
    #expect(try await desk.outline().contains("Row copy"))
  }
}
