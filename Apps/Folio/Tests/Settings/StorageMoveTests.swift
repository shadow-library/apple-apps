import FolioCore
import Foundation
import ShadowAppShell
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import Folio

/// Moving to another storage, which no UI test reaches, since those run without sync.
@MainActor
@Suite("Moving a workspace to another storage", TestTimeLimit.standard)
struct StorageMoveTests {
  @Test("should take pages and attachments along, and let another device follow")
  func shouldMoveToAnotherStorage() async throws {
    let phone = try WorkspaceWorld()
    let workspace = try await phone.open()
    try await phone.attach()
    try await FolioUITestSeed(workspace).seed(.workspace)
    let mac = try WorkspaceWorld(beside: phone)
    let other = try await mac.open()
    await phone.sync.runtime?.changeNotice()
    try await mac.attach()
    let titles = try await WorkspaceWorld.pages(workspace)
    #expect(titles.contains("Trip Plan"))
    #expect(try await WorkspaceWorld.pages(other) == titles)

    let runtime = try #require(phone.sync.runtime)
    guard case .moved(_, let location) = try await runtime.moveVault(to: phone.otherSettings) else {
      Issue.record("The workspace was not moved")
      return
    }
    #expect(location.settings == phone.otherSettings)
    #expect(try phone.locations.load() == .attached(location))
    try await PageWrites(workspace).createPage(PageDraft(title: "Written After the Move"), in: .workspace)
    await runtime.changeNotice()
    try await LibraryBench.until { phone.sync.status == .upToDate }

    let follower = try #require(mac.sync.runtime)
    await follower.changeNotice()
    guard case .vaultMoved = await follower.currentPhase else {
      Issue.record("The other device did not see the move")
      return
    }
    #expect(try await WorkspaceWorld.pages(other) == titles, "it stays as it was until its owner follows")
    guard case .moved = try await follower.followMove(to: mac.otherSettings) else {
      Issue.record("The other device did not follow")
      return
    }
    await follower.changeNotice()
    try await LibraryBench.until { mac.sync.status == .upToDate }
    #expect(try await WorkspaceWorld.pages(other) == titles + ["Written After the Move"])

    let sync = mac.sync
    let files = AttachmentStore(workspace: other) { blob in try await AttachmentStore.fetch(blob, through: sync) }
    let page: PageID = FolioUITestScenario.workspace.id("every-block")
    let picture: BlockID = FolioUITestScenario.workspace.id("every-block.image")
    let file = try #require(try await other.read { try $0.blocks(of: page) }[picture]?.attributes.file)
    let fetched = try await files.url(of: file)
    let original = try #require(try await workspace.localURL(of: file.blob))
    #expect(try Data(contentsOf: fetched) == Data(contentsOf: original))
    await phone.end()
    await mac.end()
  }
}
