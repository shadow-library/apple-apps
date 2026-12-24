import Foundation
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

extension FolioWorkspace {
  func versions(of page: PageID) async throws -> [VersionSummary] { try await read { try VersionList.load(page, in: $0) }.versions }
}

@Suite("VersionWrites", TestTimeLimit.standard)
struct VersionWritesTests {
  private static func long() -> [BlockBranch] { (0..<10).map { index in BlockBranch(Block(.paragraph, RichText(String(repeating: "word\(index) ", count: 2_000)))) } }

  @Test func shouldKeepAVersionOnlyWhenThePageChangedAndNotTooOften() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "one"))])
    let first = try #require(try await writes.snapshotIfNeeded(page))
    desk.advance(by: 3_600)
    #expect(try await writes.snapshotIfNeeded(page) == nil, "nothing changed")
    try await desk.edit(page) { tree in tree.insert([BlockBranch(Block(.paragraph, "two"))], at: BlockPosition(index: 1)) }
    let second = try #require(try await writes.snapshotIfNeeded(page))
    desk.advance(by: 9 * 60)
    try await desk.edit(page) { tree in tree.remove(tree.roots[0]) }
    #expect(try await writes.snapshotIfNeeded(page) == nil, "the last one is too young")
    let before = try #require(try await writes.snapshotIfNeeded(page, reason: .beforeRestore))
    desk.advance(by: 61)
    #expect(try await writes.snapshotIfNeeded(page) == nil, "the newest version holds the page as it is")
    let versions = try await desk.workspace.versions(of: page)
    #expect(versions.map(\.id) == [before, second, first])
    #expect(versions.map(\.blockCount) == [1, 2, 1] && versions.map(\.title) == ["Plan", "Plan", "Plan"])
    #expect(versions.map(\.reason) == [.known(.beforeRestore), .known(.automatic), .known(.automatic)])
  }

  @Test func shouldLeaveOutABlankPageAndRefuseAMissingOne() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("", [BlockBranch(Block(.paragraph))])
    #expect(try await writes.snapshotIfNeeded(page) == nil)
    await #expect(throws: FolioError.self) { try await writes.snapshotIfNeeded(.new()) }
    let named = try await writes.save(page, named: "Empty")
    desk.advance(by: 1)
    try await desk.workspace.write { _, transaction in try PageRecord.edit(page, in: &transaction) { $0.title = "Now" } }
    try await writes.snapshotIfNeeded(page)
    desk.advance(by: 700)
    try await desk.workspace.write { _, transaction in try PageRecord.edit(page, in: &transaction) { $0.title = "" } }
    #expect(try await writes.snapshotIfNeeded(page) != nil, "a page that was emptied is not a blank one")
    #expect(try await desk.workspace.versions(of: page).last?.id == named)
  }

  @Test func shouldKeepALongPageInABlobAndReadItBack() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Long", Self.long())
    let id = try await writes.save(page, named: " First draft ")
    let record = try await desk.workspace.read { try $0.versions(of: page) }[0]
    guard case .blob(let blob) = record.body else {
      Issue.record("a long body stands in the record")
      return
    }
    let url = try #require(try await desk.workspace.localURL(of: blob))
    let summary = try await desk.workspace.versions(of: page)[0]
    #expect(summary.name == "First draft" && summary.bytes > SnapshotStorage.inlineLimit)
    #expect(try Data(contentsOf: url).count < summary.bytes / 10)
    let detail = try await writes.detail(id)
    let blocks = try await desk.blocks(of: page)
    #expect(detail.snapshot.blocks == blocks && detail.summary == summary && detail.missingFiles.isEmpty)
    #expect(detail.snapshot.digest == record.digest)
  }

  @Test func shouldKeepALongPageInlineInMemory() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    let page = try await workspace.write { moment, transaction in
      let id: PageID = moment.newID()
      let record = PageRecord(id: id, createdAt: moment.millis, title: "Long", place: PagePlace(.workspace, rank: .first))
      try BundleWriter.write(ContentBundle(roots: [id], pages: [id: PageContent(record, blocks: BlockTree(id, Self.long()))]), into: .workspace, at: moment, in: &transaction)
      return id
    }
    let writes = VersionWrites(workspace)
    let id = try await writes.save(page, named: "Kept")
    let detail = try await writes.detail(id)
    let blocks = try await workspace.read { try $0.blocks(of: page) }
    #expect(detail.snapshot.blocks == blocks)
    #expect(detail.summary.bytes > SnapshotStorage.inlineLimit)
  }

  @Test func shouldSayThatALongVersionIsNotHereAndFetchItWhenItCan() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Long", Self.long())
    let id = try await VersionWrites(desk.workspace).save(page, named: "Draft")
    try await desk.send(to: other)
    let error = await #expect(throws: FolioError.self) { try await VersionWrites(other.workspace).detail(id) }
    #expect(error?.code == FolioError.Code.versionNotHere.rawValue)
    #expect(try await other.workspace.versions(of: page).map(\.id) == [id], "the list needs no blob")
    let workspace = desk.workspace
    let fetching = VersionWrites(other.workspace) { blob in try #require(try await workspace.localURL(of: blob)) }
    #expect(try await fetching.detail(id).snapshot.blocks.count == 10)
  }

  @Test func shouldNameAVersionAndRenameIt() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "one"))])
    let automatic = try #require(try await writes.snapshotIfNeeded(page))
    let named = try await writes.name(automatic, "Sent")
    let renamed = try await writes.name(named, "Sent to print")
    #expect(renamed == named && named != automatic)
    let versions = try await desk.workspace.versions(of: page)
    #expect(versions.map(\.id) == [named] && versions[0].name == "Sent to print" && versions[0].reason == .known(.named))
    #expect(try await writes.detail(named).snapshot.blocks.count == 1)
    let empty = await #expect(throws: FolioError.self) { try await writes.name(named, " \n") }
    #expect(empty?.code == FolioError.Code.versionNameEmpty.rawValue)
    try await writes.delete([named, automatic, .new()])
    #expect(try await desk.workspace.versions(of: page).isEmpty)
  }

  @Test func shouldKeepAVersionNamedOnOneDeviceWhileTheOtherThinsItOut() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "0"))])
    var ids = [VersionID]()
    for index in 1...6 {
      try await desk.edit(page) { tree in tree.update(tree.roots[0]) { $0.text = RichText("\(index)") } }
      ids.append(try #require(try await writes.snapshotIfNeeded(page)))
      desk.advance(by: 700)
    }
    desk.advance(by: 3 * 86_400)
    other.advance(by: 3 * 86_400 + 6 * 700)
    try await desk.exchange(with: other)
    let named = try await writes.name(ids[2], "The good one")
    let sameName = try await VersionWrites(other.workspace).name(ids[3], "Another")
    #expect(try await VersionWrites(other.workspace).thin() == 4)
    try await desk.exchange(with: other)
    for device in [desk, other] {
      let left = try await device.workspace.versions(of: page)
      #expect(left.map(\.id) == [ids[5], sameName, named])
      #expect(try await VersionWrites(device.workspace).detail(named).snapshot.blocks.count == 1)
    }
  }

  @Test func shouldMakeOneVersionWhenTwoDevicesNameIt() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "one"))])
    let id = try #require(try await VersionWrites(desk.workspace).snapshotIfNeeded(page))
    try await desk.exchange(with: other)
    try await VersionWrites(desk.workspace).name(id, "Mine")
    other.advance(by: 5)
    try await VersionWrites(other.workspace).name(id, "Theirs")
    try await desk.exchange(with: other)
    let lists = (try await desk.workspace.versions(of: page), try await other.workspace.versions(of: page))
    #expect(lists.0 == lists.1 && lists.0.map(\.name) == ["Theirs"])
  }

  @Test func shouldFreeTheBlobOfADeletedVersion() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Long", Self.long())
    let id = try await writes.save(page, named: "Draft")
    let blobs = try #require(desk.workspace.blobs)
    desk.advance(by: 2 * 86_400)
    #expect(try await blobs.releaseUnnamed(olderThan: .seconds(60)) == .released(count: 0, bytes: 0))
    try await writes.delete([id])
    guard case .released(let count, _) = try await blobs.releaseUnnamed(olderThan: .seconds(60)) else {
      Issue.record("not released")
      return
    }
    #expect(count == 1)
  }

  @Test func shouldCompareAVersionWithNowAndWithALaterOne() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let page = try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "one two"))])
    let first = try await writes.save(page, named: "First")
    try await desk.edit(page) { tree in tree.update(tree.roots[0]) { $0.text = "one three" } }
    desk.advance(by: 1)
    let second = try await writes.save(page, named: "Second")
    try await desk.edit(page) { tree in tree.remove(tree.roots[0]) }
    #expect(TextDiffTests.line(try await writes.changes(since: first, until: second).tree.blocks[0].text) == "one [-two-]{+three+}")
    #expect(try await writes.changes(since: first).tree.blocks.map(\.kind) == [.removed])
    #expect(try await writes.changes(since: second, until: second).isSame)
  }
}
