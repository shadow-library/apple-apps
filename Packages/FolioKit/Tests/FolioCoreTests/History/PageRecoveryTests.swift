import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("PageRecovery", TestTimeLimit.standard)
struct PageRecoveryTests {
  private static func recovered<Scope>(_ id: FolioID<Scope>) -> FolioID<Scope> { PageRecovery.recovered(id) }

  /// Sends what a device has not sent yet, and notes that as a sync does.
  private static func upload(_ desk: TestDesk, to others: TestDesk...) async throws {
    let changes = try await desk.workspace.store.pendingChanges(limit: .max)
    for other in others { _ = try await other.workspace.store.applyRemote(changes.map(\.line)) }
    if let last = changes.last { try await desk.workspace.store.dropChanges(through: last.sequence) }
  }

  private static func keep(_ desk: TestDesk) async throws { try await ConflictKeeper(desk.workspace).keep() }

  /// A page with two lines and a page inside it, put in the trash 29 days ago on all of three devices.
  private static func trashed() async throws -> (desk: TestDesk, away: TestDesk, third: TestDesk, page: PageID, inner: PageID, lines: [BlockID]) {
    let (desk, away, third) = (try TestDesk(), try TestDesk(seed: 2), try TestDesk(seed: 3))
    let lines = [Block(.paragraph, "first"), Block(.todo, "second")]
    let page = try await desk.addPage("Plan", lines.map { BlockBranch($0) })
    let inner = try await desk.addPage("Details", [BlockBranch(Block(.paragraph, "inside"))], in: .page(page))
    try await desk.pages.trash([page])
    try await upload(desk, to: away, third)
    for device in [desk, away, third] { device.advance(by: 29 * 86_400) }
    return (desk, away, third, page, inner, lines.map(\.id))
  }

  @Test func shouldMakeANewPageOfOneRestoredWhereItsDeletionHadNotArrived() async throws {
    let (desk, away, _, page, inner, lines) = try await Self.trashed()
    try await away.pages.restore([page])
    let added = Block(.paragraph, "added here")
    try await away.edit(page) { tree in
      tree.update(lines[0]) { $0.text = "written on the way" }
      tree.insert([BlockBranch(added)], at: BlockPosition(index: 2))
    }
    desk.advance(by: 86_400)
    #expect(try await desk.pages.expireTrash(by: .trusted).pages == 2)
    try await Self.upload(desk, to: away)
    #expect(try await away.workspace.read { try $0.stubs(of: [page, inner]) }.isEmpty)
    try await Self.keep(away)
    try await Self.upload(away, to: desk)
    try await Self.keep(desk)
    for device in [desk, away] {
      #expect(try await device.outline() == ["Plan", " Details"])
      #expect(try await device.texts(of: Self.recovered(page)) == ["written on the way", "second", "added here"])
      #expect(try await device.blocks(of: Self.recovered(page))[Self.recovered(lines[1])]?.type == .known(.todo))
      #expect(try await device.texts(of: Self.recovered(inner)) == ["inside"])
      #expect(try await device.workspace.read { try $0.record(BlockRecord.self, added.id.ref) } == nil, "nothing stays behind on the page that is gone")
      try await FolioReconcilerTests.expectEqualToRebuild(device.workspace.store)
    }
    try await Self.keep(away)
    #expect(try await away.changeCount() == 0, "it is recovered once")
  }

  @Test func shouldRecoverWhatWasWrittenBeforeThePageWasTrashedElsewhere() async throws {
    let (desk, away) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "first"))])
    let other = try await desk.addPage("Other", [BlockBranch(Block(.paragraph, "never touched"))])
    try await Self.upload(desk, to: away)
    let line = try #require(try await away.blocks(of: page).roots.first)
    try await away.edit(page) { $0.update(line) { $0.text = "never sent" } }
    try await desk.pages.trash([page, other])
    try await desk.pages.emptyTrash()
    try await Self.upload(desk, to: away)
    try await Self.keep(away)
    #expect(try await away.outline() == ["Plan"], "a page nothing was done to here goes")
    #expect(try await away.texts(of: Self.recovered(page)) == ["never sent"])
  }

  @Test func shouldTellWhichPagesCameBackUntilTheOwnerHasSeenThem() async throws {
    let (desk, away, _, page, inner, lines) = try await Self.trashed()
    func list(_ device: TestDesk) async throws -> [RecoveredPage] { try await device.workspace.read { try RecoveredPages.load(in: $0) } }
    let other = try await away.addPage("Other", [BlockBranch(Block(.paragraph, "sent"))])
    let line = try #require(try await away.blocks(of: other).roots.first)
    try await Self.upload(away, to: desk)
    #expect(try await list(away).isEmpty)
    try await away.pages.restore([page])
    try await away.edit(page) { $0.update(lines[0]) { $0.text = "written on the way" } }
    try await away.edit(other) { $0.update(line) { $0.text = "never sent" } }
    try await desk.pages.trash([other])
    try await desk.pages.emptyTrash()
    try await Self.upload(desk, to: away)
    try await Self.keep(away)
    let (copy, otherCopy) = (Self.recovered(page), Self.recovered(other))
    let found = try await list(away)
    #expect(Set(found.map(\.id)) == [copy, otherCopy], "the page inside is told with the one it is in")
    #expect(found.allSatisfy { $0.recoveredAt == away.workspace.moment().millis && $0.path.isEmpty })
    try await Self.upload(away, to: desk)
    #expect(try await desk.outline() == ["Plan", " Details", "Other"])
    #expect(try await list(desk).isEmpty, "only the device that brought them back tells of them")

    let recovered = RecoveredPages(away.workspace)
    try await away.pages.trash([otherCopy])
    #expect(try await list(away).map(\.id) == [copy])
    try await away.pages.restore([otherCopy])
    #expect(try await list(away).count == 2)
    try await recovered.dismiss([copy])
    #expect(try await list(away).map(\.id) == [otherCopy])
    try await away.pages.move([Self.recovered(inner)], to: .workspace)
    #expect(try await list(away).map(\.id) == [otherCopy], "what was inside a page that was seen was seen too")
    try await away.pages.trash([otherCopy])
    try await away.pages.emptyTrash()
    #expect(try await away.workspace.read { try RecoveredTable.times(in: $0) }.isEmpty)
  }

  @Test func shouldBringBackIntoTheTrashWhatWasThrownAwayHereToo() async throws {
    let (desk, away, untouched, page, _, lines) = try await Self.trashed()
    try await away.pages.restore([page])
    try await away.edit(page) { $0.update(lines[0]) { $0.text = "thrown away again" } }
    try await away.pages.trash([page])
    try await desk.pages.emptyTrash()
    try await Self.upload(desk, to: away, untouched)
    for device in [away, untouched] {
      try await Self.keep(device)
      #expect(try await device.outline().isEmpty)
    }
    #expect(try await away.workspace.read { try TrashList.load(in: $0).items.map(\.page.id) } == [Self.recovered(page)])
    #expect(try await untouched.changeCount() == 0)
  }

  @Test func shouldLeaveARestoredBackupsPagesToTheDeletionsThatCameAfterIt() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "first"))])
    let folder = try ArchiveFolder()
    let backup = try await BackupExporter(desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup"))
    desk.advance(by: 86_400)
    try await desk.pages.trash([page])
    try await desk.pages.emptyTrash()
    let restored = try TestDesk(seed: 2, start: desk.now)
    _ = try await BackupRestorer(restored.workspace).restoreExactly(from: backup.url)
    try await desk.send(to: restored)
    try await Self.keep(restored)
    #expect(try await restored.outline().isEmpty)
  }

  @Test func shouldKeepWhatTheOwnerDoesToThePageAnotherDeviceRecoversToo() async throws {
    let (desk, away, third, page, _, lines) = try await Self.trashed()
    for device in [away, third] {
      try await device.pages.restore([page])
      try await device.edit(page) { $0.update(lines[0]) { $0.text = "restored" } }
    }
    try await desk.pages.emptyTrash()
    try await Self.upload(desk, to: away, third)
    try await Self.keep(away)
    let copy = Self.recovered(page)
    try await away.editPage(copy) { $0.title = "My plan" }
    try await away.edit(copy) { $0.update(Self.recovered(lines[1])) { $0.text = "changed since" } }
    third.advance(by: 86_400)
    try await Self.keep(third)
    try await away.exchange(with: third)
    for device in [away, third] {
      #expect(try await device.outline() == ["My plan", " Details"])
      #expect(try await device.texts(of: copy) == ["restored", "changed since"])
    }
  }
}
