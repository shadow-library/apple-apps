import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("VersionRestore", TestTimeLimit.standard)
struct VersionRestoreTests {
  private static func branches(_ texts: String...) -> [BlockBranch] { texts.map { BlockBranch(Block(.paragraph, RichText($0))) } }
  private static func texts(_ tree: BlockTree) -> [String] { tree.ordered.compactMap { tree[$0]?.text.plain } }

  private static func snapshot(_ page: PageID, on desk: TestDesk) async throws -> PageSnapshot {
    try #require(try await desk.workspace.read { try PageSnapshot.load(page, in: $0) })
  }

  @Test func shouldBringBackWhatThePageWasAndTakeThatBack() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Plan", Self.branches("a", "b", "c"))
    let ids = try await desk.blocks(of: page).ordered
    let version = try #require(try await writes.snapshotIfNeeded(page))
    let before = try await Self.snapshot(page, on: desk)
    try await desk.edit(page) { tree in
      tree.remove(ids[0])
      tree.update(ids[1]) { $0.text = "changed" }
      tree.move([ids[2]], to: BlockPosition(index: 0))
      tree.insert([BlockBranch(Block(.paragraph, "new"))], at: BlockPosition(index: 0))
    }
    try await desk.workspace.write { _, transaction in
      try PageRecord.edit(page, in: &transaction) {
        $0.title = "Other"
        $0.icon = .emoji("x")
        $0.summary = "about"
      }
    }
    let after = try await Self.snapshot(page, on: desk)
    desk.advance(by: 5)
    let restoration = try await writes.restore(version)
    #expect(try await Self.snapshot(page, on: desk) == before)
    #expect(try await desk.blocks(of: page).ordered == ids)
    #expect(restoration.missingFiles.isEmpty)
    let saved = try #require(restoration.saved)
    let versions = try await desk.workspace.versions(of: page)
    #expect(versions.map(\.id) == [saved, version] && versions[0].reason == .known(.beforeRestore))
    #expect(try await writes.restore(version).saved == nil, "the page already is what the version has")
    _ = try await writes.restore(saved)
    #expect(try await Self.snapshot(page, on: desk) == after)
    #expect(try await desk.workspace.read { try ConflictList.count(in: $0) } == 0)
  }

  @Test func shouldKeepWhatAnotherDeviceWritesMeanwhile() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Plan", Self.branches("a", "b", "c"))
    let ids = try await desk.blocks(of: page).ordered
    let version = try #require(try await VersionWrites(desk.workspace).snapshotIfNeeded(page))
    try await desk.edit(page) { tree in tree.update(ids[0]) { $0.text = "a2" } }
    try await desk.exchange(with: other)
    other.advance(by: 1)
    desk.advance(by: 2)
    try await other.edit(page) { tree in
      tree.update(ids[1]) { $0.text = "b2" }
      tree.insert([BlockBranch(Block(.paragraph, "d"))], at: BlockPosition(index: 3))
    }
    _ = try await VersionWrites(desk.workspace).restore(version)
    try await desk.exchange(with: other)
    for device in [desk, other] {
      let tree = try await device.blocks(of: page)
      #expect(Self.texts(tree) == ["a", "b2", "c", "d"])
    }
  }

  /// Whatever was done to the page since, the version is what is there after a restore, and what was there comes back from the version kept before it.
  @Test func shouldRestoreAnyTree() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    var generator = SeededGenerator(seed: 11)
    for _ in 0..<12 {
      let page = try await desk.addPage("Any", Self.branches("a", "b", "c"))
      for _ in 0..<2 {
        let seeds = (generator.next(), generator.next())
        try await desk.edit(page) { tree in Self.edit(&tree, seed: seeds.0) }
        desk.advance(by: 700)
        let old = try await Self.snapshot(page, on: desk)
        let version = try await writes.save(page, named: "Old")
        try await desk.edit(page) { tree in Self.edit(&tree, seed: seeds.1) }
        let new = try await Self.snapshot(page, on: desk)
        desk.advance(by: 1)
        let saved = try await writes.restore(version).saved
        #expect(try await Self.snapshot(page, on: desk).digest == old.digest)
        guard let saved else { continue }
        desk.advance(by: 1)
        _ = try await writes.restore(saved)
        #expect(try await Self.snapshot(page, on: desk).digest == new.digest)
      }
    }
    #expect(try await desk.workspace.read { try ConflictList.count(in: $0) } == 0)
  }

  private static func edit(_ tree: inout BlockTree, seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    for _ in 0..<8 { BlockTreeTests.randomEdit(&tree, using: &generator) }
  }

  @Test func shouldGiveABlockANewIDWhereItsOldOneIsTakenOrSpent() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.toggle, "parent"), Self.branches("child")), BlockBranch(Block(.paragraph, "spent"))])
    let elsewhere = try await desk.addPage("Elsewhere")
    let ids = try await desk.blocks(of: page).ordered
    let version = try #require(try await writes.snapshotIfNeeded(page))
    try await desk.workspace.write { _, transaction in
      try BlockRecord.edit(ids[0], in: &transaction) { $0.place = BlockPlace(page: elsewhere, parent: nil, rank: .first) }
      try BlockRecord.edit(ids[1], in: &transaction) { $0.place = BlockPlace(page: elsewhere, parent: ids[0], rank: .first) }
      try BlockRecord.purge(ids[2].ref, in: &transaction)
    }
    _ = try await writes.restore(version)
    let tree = try await desk.blocks(of: page)
    #expect(Self.texts(tree) == ["parent", "child", "spent"] && Set(tree.ordered).isDisjoint(with: ids))
    #expect(tree.children(of: tree.ordered[0]) == [tree.ordered[1]])
    #expect(try await desk.blocks(of: elsewhere).ordered == [ids[0], ids[1]], "a block that was moved away stays there")
  }

  @Test func shouldRestoreTagsButNotADeletedOne() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Plan")
    let tags = try await desk.workspace.write { moment, transaction in
      let tags = ["work", "gone", "late"].map { TagRecord(id: moment.newID(), name: $0) }
      for tag in tags { try tag.create(in: &transaction) }
      for tag in tags[..<2] { try PageTagRecord(page: page, tag: tag.id, addedAt: 1).put(in: &transaction) }
      return tags.map(\.id)
    }
    let version = try await writes.save(page, named: "Tagged")
    try await desk.workspace.write { _, transaction in
      for tag in tags[..<2] { try PageTagRecord.remove(FolioKey.pageTag(page, tag).ref, in: &transaction) }
      try PageTagRecord(page: page, tag: tags[2], addedAt: 2).put(in: &transaction)
      try TagRecord.remove(tags[1], in: &transaction)
    }
    _ = try await writes.restore(version)
    #expect(try await desk.workspace.read { try $0.pageTags(of: page) }.map(\.tag) == [tags[0]])
  }

  @Test func shouldRestoreADatabaseAndARow() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let bundle = ContentBundleTests.sample(desk.workspace.moment())
    try await desk.workspace.write { moment, transaction in try BundleWriter.write(bundle, at: moment, in: &transaction) }
    let database = try #require(bundle.pages.values.first { $0.database != nil })
    let row = try #require(bundle.pages.values.first { $0.page.place.container == .database(database.page.id) })
    let (status, copy) = (try #require(database.database?.properties.first), try #require(database.database?.properties.last))
    let before = (try await Self.snapshot(database.page.id, on: desk), try await Self.snapshot(row.page.id, on: desk))
    let versions = (try await writes.save(database.page.id, named: "Database"), try await writes.save(row.page.id, named: "Row"))
    try await desk.workspace.write { moment, transaction in
      try PropertyRecord.edit(status.id, in: &transaction) { $0.name = "State" }
      try PropertyRecord.remove(copy.id, in: &transaction)
      let ranks = Rank.between(copy.rank, nil, count: 2) ?? []
      try PropertyRecord(id: moment.newID(), database: database.page.id, name: "Due", type: .date, rank: ranks[0]).create(in: &transaction)
      try OptionRecord(id: moment.newID(), property: status.id, name: "Later", rank: ranks[1]).create(in: &transaction)
      try CellRecord(row: row.page.id, property: status.id, value: nil).save(in: &transaction)
    }
    desk.advance(by: 1)
    _ = try await writes.restore(versions.0)
    let after = try await Self.snapshot(database.page.id, on: desk)
    #expect(after.database?.properties == before.0.database?.properties && after.database?.views == before.0.database?.views)
    #expect(after.database?.options.map(\.name) == ["Done", "Later"], "a choice made since may be one that rows hold")
    _ = try await writes.restore(versions.1)
    #expect(try await Self.snapshot(row.page.id, on: desk) == before.1)
  }

  @Test func shouldSayWhichFilesAreGone() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let here = try await desk.workspace.addFile(Data("picture".utf8), name: "here.png", type: "public.png")
    let gone = FileReference(blob: .random(), name: "gone.png", type: "public.png", bytes: 12)
    let blocks = [here, gone].map { file in
      var attributes = BlockAttributes()
      attributes.file = file
      return BlockBranch(Block(.image, attributes: attributes))
    }
    let page = try await desk.addPage("Pictures", blocks)
    let version = try await writes.save(page, named: "Both")
    try await desk.edit(page) { tree in for id in tree.ordered { tree.remove(id) } }
    #expect(try await writes.detail(version).missingFiles == [gone])
    #expect(try await writes.restore(version).missingFiles == [gone])
    #expect(try await writes.restoreAsCopy(version).missingFiles == [gone])
    #expect(try await desk.blocks(of: page).count == 2)
  }

  @Test func shouldCopyAVersionRightAfterItsPage() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let home = try await desk.addPage("Home")
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.toggle, "a"), Self.branches("b"))], in: .page(home))
    let next = try await desk.addPage("Next", in: .page(home))
    let version = try await writes.save(page, named: "Old")
    let ids = try await desk.blocks(of: page).ordered
    try await desk.edit(page) { tree in tree.remove(ids[0]) }
    let copy = try await writes.restoreAsCopy(version, title: "Plan (old)")
    let children = try await desk.workspace.read { try $0.pages(in: .page(home)) }
    #expect(children.map(\.id) == [page, copy.page, next] && children[1].title == "Plan (old)")
    let tree = try await desk.blocks(of: copy.page)
    #expect(Self.texts(tree) == ["a", "b"] && Set(tree.ordered).isDisjoint(with: ids))
    #expect(try await desk.blocks(of: page).isEmpty, "the page itself stays as it is")
    #expect(try await desk.workspace.versions(of: page).count == 1)
  }

  @Test func shouldCopyToTheWorkspaceWhenThePageIsOutOfSight() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let trashed = try await desk.addPage("Trashed")
    let page = try await desk.addPage("Inside", in: .page(trashed))
    let orphan = try await desk.addPage("Orphan", in: .page(.new()))
    try await desk.workspace.write { moment, transaction in try PageRecord.edit(trashed, in: &transaction) { $0.trashedAt = moment.millis } }
    for hidden in [page, orphan] {
      let copy = try await writes.restoreAsCopy(try await writes.save(hidden, named: "Old"))
      #expect(try await desk.workspace.read { try $0.page(copy.page) }?.place.container == .workspace)
      #expect(try await desk.workspace.read { try $0.isLive(copy.page) })
    }
  }

  @Test func shouldRefuseAVersionWhosePageIsGone() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    await #expect(throws: FolioError.self) { try await writes.restore(.new()) }
    let page = try await desk.addPage("Plan")
    let version = try await writes.save(page, named: "Old")
    try await desk.workspace.write { _, transaction in try PageRecord.purge(page.ref, in: &transaction) }
    await #expect(throws: FolioError.self) { try await writes.restore(version) }
    #expect(try await desk.workspace.versions(of: page).count == 1)
    let copy = try await writes.restoreAsCopy(version)
    #expect(try await desk.workspace.read { try $0.page(copy.page) }?.title == "Plan")
  }
}
