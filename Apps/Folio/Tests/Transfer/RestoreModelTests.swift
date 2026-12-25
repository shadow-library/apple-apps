import FolioCore
import Foundation
import ShadowAppShell
import ShadowSyncRuntime
import Testing

@testable import Folio

@Suite("Restoring a backup", TestTimeLimit.standard)
@MainActor
struct RestoreModelTests {
  @MainActor
  private final class Sync {
    var standing = SyncStanding.looking
  }

  @Test("should make an empty workspace exactly what the backup holds")
  func shouldRestoreExactlyIntoAnEmptyWorkspace() async throws {
    let bench = try TransferBench()
    let old = try bench.workspace("Old")
    let page = try await bench.page("Plan", in: old)
    let new = try bench.workspace("New")
    let model = RestoreModel(file: try await bench.backup(of: old), workspace: new, backups: bench.backups(of: new))
    await model.check()
    #expect(model.phase == .ready && model.placement == .exactly && model.summary?.counts.pages == 1)
    model.restore()
    try await LibraryBench.until { !model.isBusy }
    guard case .done(.exactly(let restored)) = model.phase else {
      Issue.record("The backup was not restored.")
      return
    }
    #expect(restored.missing.isEmpty)
    let found = try await new.read { reads in try reads.page(page)?.title }
    #expect(found == "Plan")
    let kept = try await bench.backups(of: new).entries()
    #expect(kept.isEmpty)
  }

  @Test("should bring a backup into a workspace in use as a copy, after a backup of what is there")
  func shouldRestoreAsACopy() async throws {
    let bench = try TransferBench()
    let old = try bench.workspace("Old")
    _ = try await bench.page("Plan", in: old)
    let file = try await bench.backup(of: old)
    let new = try bench.workspace("New")
    _ = try await bench.page("Mine", in: new)
    let backups = bench.backups(of: new)
    let model = RestoreModel(file: file, workspace: new, backups: backups)
    await model.check()
    #expect(model.placement == .copy)
    model.restore()
    try await LibraryBench.until { !model.isBusy }
    guard case .done(.copied(let content)) = model.phase else {
      Issue.record("The backup was not restored: \(model.phase)")
      return
    }
    #expect(content.pages == 1)
    let titles = try await bench.titles(in: new)
    #expect(titles == ["Mine", model.folderTitle])
    let kept = try await backups.entries()
    #expect(kept.map(\.reason) == [.restore])
  }

  @Test("should ask again when the workspace filled up meanwhile")
  func shouldAskAgainWhenTheWorkspaceIsNoLongerEmpty() async throws {
    let bench = try TransferBench()
    let old = try bench.workspace("Old")
    _ = try await bench.page("Plan", in: old)
    let new = try bench.workspace("New")
    let model = RestoreModel(file: try await bench.backup(of: old), workspace: new, backups: bench.backups(of: new))
    await model.check()
    #expect(model.placement == .exactly)
    _ = try await bench.page("Mine", in: new)
    model.restore()
    try await LibraryBench.until { !model.isBusy }
    #expect(model.phase == .ready && model.placement == .copy && model.placementChanged)
    let titles = try await bench.titles(in: new)
    #expect(titles == ["Mine"])
  }

  @Test("should keep an empty workspace for sync while sync may still fill it")
  func shouldNotTrustAnEmptyWorkspaceWhileSyncLooks() async throws {
    let bench = try TransferBench()
    let old = try bench.workspace("Old")
    _ = try await bench.page("Plan", in: old)
    let new = try bench.workspace("New")
    let sync = Sync()
    let model = RestoreModel(file: try await bench.backup(of: old), workspace: new, backups: bench.backups(of: new), standing: { sync.standing })
    await model.check()
    #expect(model.placement == .copyWhileSyncLooks)
    sync.standing = .stuck
    await model.placeAgain()
    #expect(model.placement == .copyWhileSyncIsStuck)
    sync.standing = .settled
    await model.placeAgain()
    #expect(model.placement == .exactly)
  }

  @Test("should say why a file is no backup, and read it again when asked")
  func shouldRefuseWhatIsNoBackup() async throws {
    let bench = try TransferBench()
    let file = bench.root.file("Notes.foliobackup")
    try Data("Not a backup".utf8).write(to: file)
    let new = try bench.workspace("New")
    let model = RestoreModel(file: file, workspace: new, backups: bench.backups(of: new))
    await model.check()
    guard case .unusable(let failure) = model.phase else {
      Issue.record("The file was taken for a backup.")
      return
    }
    #expect(failure.error.detail == FolioError.Code.backupFormat.rawValue && failure.error.headline == TransferErrors.headline(of: .backupFormat, during: .restoring))
    model.checkAgain()
    #expect(model.phase == .checking && model.attempt == 1)
  }

  @Test("should name a file that is not there")
  func shouldSayThatAFileCannotBeOpened() async throws {
    let bench = try TransferBench()
    let new = try bench.workspace("New")
    let model = RestoreModel(file: bench.root.file("Gone.foliobackup"), workspace: new, backups: bench.backups(of: new))
    await model.check()
    guard case .unusable(let failure) = model.phase else {
      Issue.record("A missing file was opened.")
      return
    }
    #expect(failure.error.detail == PickedFileError.unavailable.code)
  }

  @Test("should trust that sync is off only once it has looked")
  func shouldReadTheStandingOfSync() {
    #expect(SyncStanding(.upToDate, phase: nil) == .settled)
    #expect(SyncStanding(.off, phase: nil) == .looking)
    #expect(SyncStanding(.off, phase: .detached) == .settled)
    #expect(SyncStanding(.syncing, phase: nil) == .looking)
  }
}
