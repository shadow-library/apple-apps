import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Synchronization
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

  /// Pages can be in pages in any number, and are deleted all at once.
  @Test func shouldRecoverAPageInsideManyOthers() async throws {
    let (desk, away) = (try TestDesk(), try TestDesk(seed: 2))
    var pages = [PageID]()
    for level in 0..<120 {
      pages.append(try await desk.addPage("\(level)", [BlockBranch(Block(.paragraph, RichText("line \(level)")))], in: pages.last.map { .page($0) } ?? .workspace))
    }
    try await Self.upload(desk, to: away)
    let inner = try #require(pages.last)
    let line = try #require(try await away.blocks(of: inner).roots.first)
    try await away.edit(inner) { $0.update(line) { $0.text = "never sent" } }
    try await desk.pages.trash([pages[0]])
    try await desk.pages.emptyTrash()
    try await Self.upload(desk, to: away)
    try await Self.keep(away)
    #expect(try await away.outline() == ["119"])
    #expect(try await away.texts(of: Self.recovered(inner)) == ["never sent"])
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

  // Deletions that arrive in parts

  /// A database with a row, a value and a template on two devices. The second adds a line to the row and to the template.
  private static func tasks(beforeWrite: @escaping @Sendable () -> Void = {}) async throws -> (desk: TestDesk, away: TestDesk, database: PageID) {
    let (desk, away) = (try TestDesk(), try TestDesk(seed: 2, beforeWrite: beforeWrite))
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Tasks"), in: .workspace).page
    let state = try await desk.databases.addProperty(PropertyDraft("State", .select, options: [OptionDraft("Open"), OptionDraft("Done")]), to: database)
    let options = try await desk.workspace.read { try $0.options(of: state).map(\.id) }
    let row = try await desk.databases.addRow(to: database, title: "Call", cells: [state: .option(options[1])])
    let template = try await desk.templates.create(.page, named: "Weekly", for: database)
    try await upload(desk, to: away)
    for page in [row, template.root] { try await away.edit(page) { $0.insert([BlockBranch(Block(.paragraph, "asked"))], at: BlockPosition(index: 0)) } }
    return (desk, away, database)
  }

  /// The rows with their values and the template with its lines, by the names the owner gave them.
  private static func tasks(on device: TestDesk) async throws -> [String] {
    try await device.workspace.read { reads in
      let names = Dictionary(uniqueKeysWithValues: try reads.all(OptionRecord.self).map { ($0.id, $0.name) })
      let columns = Set(try reads.all(PropertyRecord.self).map(\.id))
      func lines(_ page: PageID) throws -> [String] {
        let tree = try reads.blocks(of: page)
        return tree.ordered.compactMap { tree[$0]?.text.plain }.filter { !$0.isEmpty }
      }
      let rows = try reads.pages(in: .workspace).flatMap { page in
        try reads.pages(in: .database(page.id)).map { row in
          let values = try reads.cells(of: row.id).filter { columns.contains($0.key) }.values.map { value in if case .option(let id) = value { names[id] ?? "?" } else { "?" } }
          return "\(page.title): \(row.title) \(values.sorted()) \(try lines(row.id))"
        }
      }
      return rows.sorted() + (try reads.templates().map { "\($0.name) \(try lines($0.root))" })
    }
  }

  @Test func shouldBringBackARowWithItsDatabaseWhoseDeletionIsStillToCome() async throws {
    var (cut, count) = (0, 0)
    repeat {
      let (desk, away, database) = try await Self.tasks()
      try await desk.pages.trash([database])
      try await Self.upload(desk, to: away)
      try await desk.pages.emptyTrash()
      let lines = try await desk.workspace.store.pendingChanges(limit: .max).map(\.line)
      for part in [lines.prefix(cut), lines.dropFirst(cut)] {
        _ = try await away.workspace.store.applyRemote(Array(part))
        try await Self.keep(away)
      }
      let found = try await Self.tasks(on: away)
      #expect(found == ["Tasks: Call [\"Done\"] [\"asked\"]", "Weekly [\"asked\"]"], "in parts of \(cut) and \(lines.count - cut)")
      try await FolioReconcilerTests.expectEqualToRebuild(away.workspace.store)
      (cut, count) = (cut + 1, lines.count)
    } while cut <= count
  }

  @Test func shouldBringBackARowWhoseNewDatabaseTheOwnerDeletedMeanwhile() async throws {
    let (desk, away, database) = try await Self.tasks()
    let later = try await desk.databases.addRow(to: database, title: "Later")
    try await Self.upload(desk, to: away)
    try await away.edit(later) { $0.insert([BlockBranch(Block(.paragraph, "asked later"))], at: BlockPosition(index: 0)) }
    try await desk.pages.trash([database])
    try await Self.upload(desk, to: away)
    try await desk.pages.emptyTrash()
    let lines = try await desk.workspace.store.pendingChanges(limit: .max).map(\.line)
    let last = try #require(try await away.workspace.read { reads in try PagePurge(database, in: reads).pages.compactMap { try reads.page($0) } }.last { $0.id != database })
    let cut = try #require(lines.firstIndex { String(decoding: $0, as: UTF8.self).contains(last.id.text) })
    _ = try await away.workspace.store.applyRemote(Array(lines[..<cut]))
    try await Self.keep(away)
    let new = Self.recovered(database)
    #expect(try await away.titles(in: .database(new)).count == 1)
    try await away.pages.trash([new])
    try await away.pages.deleteForever([new])
    _ = try await away.workspace.store.applyRemote(Array(lines[cut...]))
    try await Self.keep(away)
    #expect(try await away.titles(in: .workspace) == [last.title])
  }

  /// Both devices delete the outer page, one of them without having heard of the inner one, whose deletion then arrives in parts with the keeper at work between.
  @Test func shouldLetGoOfAPageInsideOneThatIsGoneHereAlready() async throws {
    var turn = 0
    var hasCome = true
    while hasCome {
      turn += 1
      let interruption = Interruption()
      let (desk, away) = (try TestDesk(), try TestDesk(seed: 2, beforeWrite: { interruption.pass() }))
      let outer = try await desk.addPage("Outer")
      try await Self.upload(desk, to: away)
      try await desk.addPage("Inner", [BlockBranch(Block(.paragraph, "first"))], in: .page(outer))
      for device in [desk, away] {
        try await device.pages.trash([outer])
        try await device.pages.emptyTrash()
      }
      let lines = try await desk.workspace.store.pendingChanges(limit: .max).map(\.line)
      let store = away.workspace.store
      let pages = Array(lines.suffix(2))
      _ = try await store.applyRemote(lines.dropLast(2))
      interruption.come(before: turn) { _ = try? await store.applyRemote(pages) }
      try await Self.keep(away)
      hasCome = interruption.hasCome
      if !hasCome { _ = try await store.applyRemote(pages) }
      try await Self.keep(away)
      let left = try await away.workspace.read { try $0.all(BlockRecord.self).map(\.place.page) }
      #expect(left.isEmpty, "before write \(turn)")
      #expect(try await away.outline() == [])
    }
  }

  /// Its lines went while it was out of the trash here, so they are about to come back when it goes as well.
  @Test func shouldPutNoLineOnAPageThatGoesBeforeItsLinesCameBack() async throws {
    let (desk, away, _, page, inner, _) = try await Self.trashed()
    try await away.pages.restore([page])
    try await desk.pages.emptyTrash()
    let changes = try await desk.workspace.store.pendingChanges(limit: .max).map(\.line)
    _ = try await away.workspace.store.applyRemote(changes.dropLast(2))
    try await away.pages.trash([page])
    _ = try await away.workspace.store.applyRemote(changes.suffix(2))
    try await Self.keep(away)
    #expect(try await away.outline() == [])
    #expect(try await away.texts(of: Self.recovered(inner)) == ["inside"])
    #expect(try await WorkspaceHealth(away.workspace).check().orphanedBlocks == 0)
    try await FolioReconcilerTests.expectEqualToRebuild(away.workspace.store)
  }

  /// Making pages anew takes several writes, and the next part of a sync can come between any two.
  @Test func shouldTakeInWhatIsLostWhilePagesAreMadeAnew() async throws {
    var turn = 0
    var hasCome = true
    while hasCome {
      turn += 1
      let interruption = Interruption()
      let (desk, away, database) = try await Self.tasks { interruption.pass() }
      let state = try #require(try await away.workspace.read { try $0.properties(of: database).first { $0.name == "State" } })
      let open = try #require(try await away.workspace.read { try $0.options(of: state.id).first })
      let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "first"))])
      try await Self.upload(desk, to: away)
      try await away.edit(page) { $0.insert([BlockBranch(Block(.paragraph, "changed"))], at: BlockPosition(index: 0)) }
      try await away.databases.addRow(to: database, title: "New", cells: [state.id: .option(open.id)])
      try await desk.pages.trash([page])
      try await desk.pages.emptyTrash()
      try await Self.upload(desk, to: away)
      try await desk.pages.trash([database])
      try await desk.pages.emptyTrash()
      let lines = try await desk.workspace.store.pendingChanges(limit: .max).map(\.line)
      let store = away.workspace.store
      interruption.come(before: turn) { _ = try? await store.applyRemote(lines) }
      try await Self.keep(away)
      hasCome = interruption.hasCome
      guard hasCome else { break }
      try await Self.keep(away)
      #expect(try await away.texts(of: Self.recovered(page)) == ["changed", "first"])
      #expect(
        try await Self.tasks(on: away) == ["Tasks: Call [\"Done\"] [\"asked\"]", "Tasks: New [\"Open\"] []", "Weekly [\"asked\"]"], "before write \(turn)")
      #expect(try await away.workspace.read { reads in try reads.run { try LostRecordTable.pending(in: $0) } }.isEmpty)
      try await FolioReconcilerTests.expectEqualToRebuild(store)
    }
    #expect(turn > 5)
  }

  /// A window whose page is gone makes it anew for the words it still holds, while the keeper that follows the store is at the same.
  @Test func shouldMakePagesAnewWhereTwoRunsMeet() async throws {
    var turn = 0
    var hasCome = true
    while hasCome {
      turn += 1
      let interruption = Interruption()
      let (desk, away, database) = try await Self.tasks { interruption.pass() }
      try await desk.pages.trash([database])
      try await desk.pages.emptyTrash()
      try await Self.upload(desk, to: away)
      let recovery = PageRecovery(workspace: away.workspace)
      let other = Mutex<Task<Void, any Error>?>(nil)
      interruption.come(before: turn) { other.withLock { $0 = Task { try await recovery.run() } } }
      try await recovery.run()
      try await other.withLock { $0 }?.value
      hasCome = interruption.hasCome
      #expect(try await Self.tasks(on: away) == ["Tasks: Call [\"Done\"] [\"asked\"]", "Weekly [\"asked\"]"], "before write \(turn)")
      #expect(try await away.workspace.read { reads in try reads.run { try LostRecordTable.pending(in: $0) } }.isEmpty)
      try await FolioReconcilerTests.expectEqualToRebuild(away.workspace.store)
    }
    #expect(turn > 5)
  }

  /// Another device made the page anew already, and a third deletes that one while this one is at it.
  @Test func shouldMakeAWholePageWhereTheNewOneIsDeletedMeanwhile() async throws {
    var turn = 0
    var hasCome = true
    while hasCome {
      turn += 1
      let interruption = Interruption()
      let (desk, away, third) = (try TestDesk(), try TestDesk(seed: 2, beforeWrite: { interruption.pass() }), try TestDesk(seed: 3))
      let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "first"))])
      try await Self.upload(desk, to: away, third)
      try await third.edit(page) { $0.insert([BlockBranch(Block(.paragraph, "third"))], at: BlockPosition(index: 1)) }
      try await away.edit(page) { $0.insert([BlockBranch(Block(.paragraph, "away"))], at: BlockPosition(index: 1)) }
      try await desk.pages.trash([page])
      try await desk.pages.emptyTrash()
      try await Self.upload(desk, to: away, third)
      try await Self.keep(third)
      let made = try await third.workspace.store.pendingChanges(limit: .max).map(\.line)
      _ = try await desk.workspace.store.applyRemote(made)
      try await desk.pages.trash([Self.recovered(page)])
      try await desk.pages.emptyTrash()
      let deleted = try await desk.workspace.store.pendingChanges(limit: .max).map(\.line)
      let store = away.workspace.store
      interruption.come(before: turn) { _ = try? await store.applyRemote(made + deleted) }
      try await Self.keep(away)
      hasCome = interruption.hasCome
      guard hasCome else { break }
      try await Self.keep(away)
      let titles = try await away.titles(in: .workspace)
      let new = try #require(try await away.workspace.read { try $0.pages(in: .workspace).first })
      let texts = try await away.texts(of: new.id)
      #expect(titles == ["Plan"] && texts.first == "first" && texts.contains("away"), "before write \(turn): \(titles) \(texts)")
      try await FolioReconcilerTests.expectEqualToRebuild(store)
    }
    #expect(turn > 5)
  }
}

/// Lets something else happen before one of a device's next writes.
private final class Interruption: Sendable {
  private struct State {
    var writes = 0
    var body: (@Sendable () async -> Void)?
  }

  private let state = Mutex(State())

  var hasCome: Bool { state.withLock { $0.body == nil } }

  func come(before write: Int, _ body: @escaping @Sendable () async -> Void) { state.withLock { $0 = State(writes: write, body: body) } }

  func pass() {
    let body = state.withLock { state in
      state.writes -= 1
      guard state.writes == 0 else { return nil as (@Sendable () async -> Void)? }
      defer { state.body = nil }
      return state.body
    }
    guard let body else { return }
    let isDone = DispatchSemaphore(value: 0)
    Task.detached {
      await body()
      isDone.signal()
    }
    isDone.wait()
  }
}
