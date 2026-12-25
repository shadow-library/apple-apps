import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import Folio

@MainActor
@Suite("WorkspaceDeletion", TestTimeLimit.standard)
struct WorkspaceDeletionTests {
  @Test("should turn sync off, delete the files and the device's choices, and open an empty workspace")
  func shouldDeleteEverythingOnThisDevice() async throws {
    let world = try WorkspaceWorld()
    let workspace = try await world.open()
    try await world.attach()
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace).page
    let file = try await workspace.addFile(Data("picture".utf8), name: "a.png", type: "public.png")
    let blob = try #require(try await workspace.localURL(of: file.blob))
    let backups = world.location.directory.appending(path: "Default.backups", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    let export = try TransferFolder(in: world.temporary)
    let keys = ["onboarding.answer", "sidebar.open", "appearance", "sync.recovery-recipient.v"].map { "com.shadow.apps.folio.\($0)" }
    for key in keys + ["other.app.key"] { world.defaults.set("x", forKey: key) }
    await world.sync.runtime?.changeNotice()
    let uploaded = try await world.storage.listAll(prefix: "").count

    let deletion = world.deletion()
    try await deletion.delete()

    #expect(deletion.notice == .deleted && !deletion.isRunning && world.reopenings == 1)
    #expect(deletion.deletions == 1, "a window that was opened on one of its pages has to leave it")
    let reopened = try #require(world.vault.opened)
    #expect(reopened.store !== workspace.store && world.holder.services?.workspace.store === reopened.store)
    #expect(try await reopened.read { try $0.page(page) } == nil)
    #expect(try await BackupRestorer(reopened).isEmpty())
    #expect(!FileManager.default.fileExists(atPath: blob.path(percentEncoded: false)) && !FileManager.default.fileExists(atPath: backups.path(percentEncoded: false)))
    #expect(!FileManager.default.fileExists(atPath: export.url.path(percentEncoded: false)), "an export that was shared goes too")
    #expect(try FileManager.default.contentsOfDirectory(atPath: world.location.directory.path(percentEncoded: false)) == ["Default"])
    #expect(keys.map { world.defaults.string(forKey: $0) } == [nil, nil, "x", "x"] && world.defaults.string(forKey: "other.app.key") == "x")
    #expect(try world.locations.load() == .turnedOff(.disconnected), "a later launch must not bring the workspace back by itself")
    #expect(world.sync.status == .off)
    #expect(try await world.storage.listAll(prefix: "").count == uploaded, "what sync sent stays")
    await world.end()
  }

  @Test("should never let another device hear of a deletion, and bring the workspace back from the storage")
  func shouldLeaveTheOtherDevicesAlone() async throws {
    let phone = try WorkspaceWorld()
    let workspace = try await phone.open()
    try await phone.attach()
    try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace)
    await phone.sync.runtime?.changeNotice()
    let mac = try WorkspaceWorld(beside: phone)
    let other = try await mac.open()
    try await mac.attach()
    #expect(try await WorkspaceWorld.pages(other) == ["Diary"])

    try await phone.deletion().delete()
    await mac.sync.runtime?.changeNotice()
    #expect(try await WorkspaceWorld.pages(other) == ["Diary"])

    try await phone.attach()
    let back = try #require(phone.vault.opened)
    #expect(try await WorkspaceWorld.pages(back) == ["Diary"])
    await phone.end()
    await mac.end()
  }

  @Test("should delete nothing while sync has not started or cannot be turned off")
  func shouldDeleteNothingWhileSyncStays() async throws {
    let world = try WorkspaceWorld()
    await world.vault.open()
    let workspace = try #require(world.vault.opened)
    try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace)
    let deletion = world.deletion()
    await #expect(throws: WorkspaceDeletionError.syncNotReady) { try await deletion.delete() }

    await world.follow()
    try await world.attach()
    let folder = world.directory.appending(path: "Sync")
    try FileManager.default.removeItem(at: folder)
    try Data().write(to: folder)
    await #expect(throws: WorkspaceDeletionError.self) { try await deletion.delete() }

    #expect(world.vault.opened?.store === workspace.store && deletion.notice == nil && !deletion.isRunning && world.reopenings == 0)
    #expect(try await WorkspaceWorld.pages(workspace) == ["Diary"])
    await world.end()
  }

  @Test("should keep the workspace and the device's choices when its files cannot be moved")
  func shouldKeepWhatCannotBeMoved() async throws {
    let world = try WorkspaceWorld(syncs: false)
    let workspace = try await world.open()
    try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace)
    world.defaults.set("synced", forKey: OnboardingAnswer.key)
    let deletion = world.deletion { _ in throw CocoaError(.fileWriteNoPermission) }
    try await deletion.delete()

    #expect(deletion.notice == .kept(wasSyncing: false) && deletion.deletions == 0)
    let reopened = try #require(world.vault.opened)
    #expect(try await WorkspaceWorld.pages(reopened) == ["Diary"])
    #expect(world.defaults.string(forKey: OnboardingAnswer.key) == "synced")
    await world.end()
  }

  @Test("should say that sync is off only when it was on")
  func shouldSayWhatBecameOfSync() async throws {
    for connects in [false, true] {
      let world = try WorkspaceWorld()
      try await world.open()
      if connects { try await world.attach() }
      let deletion = world.deletion { _ in throw CocoaError(.fileWriteNoPermission) }
      try await deletion.delete()
      #expect(deletion.notice == .kept(wasSyncing: connects))
      await world.end()
    }
  }

  @Test("should delete once when it is asked twice at the same time")
  func shouldDeleteOnce() async throws {
    let world = try WorkspaceWorld(syncs: false)
    try await world.open()
    let deletion = world.deletion()
    async let first: Void = deletion.delete()
    async let second: Void = deletion.delete()
    _ = try await (first, second)
    #expect(world.reopenings == 1 && deletion.notice == .deleted)
    await world.end()
  }

  @Test("should end a deletion at the next launch that was stopped after it had decided, and only then forget the device's choices")
  func shouldEndAnInterruptedDeletion() async throws {
    let world = try WorkspaceWorld(syncs: false)
    let workspace = try await world.open()
    try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace)
    await world.holder.close()
    try workspace.store.close()
    let folders = WorkspaceFolders(world.location)
    #expect(!folders.wasInterrupted)
    try folders.setAside()
    #expect(folders.wasInterrupted)

    let location = world.location
    world.defaults.set("synced", forKey: OnboardingAnswer.key)
    WorkspaceDeletion.endInterrupted(at: .vault(location), defaults: world.defaults)
    #expect(world.defaults.string(forKey: OnboardingAnswer.key) == nil)

    // A file that would not go leaves its folder behind; by then there is a new workspace, whose choices stay.
    let left = location.directory.appending(path: "Deleted-left", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
    let new = try await FolioVaultOpener.open(.vault(location))
    #expect(try await BackupRestorer(new).isEmpty())
    world.defaults.set("local", forKey: OnboardingAnswer.key)
    WorkspaceDeletion.endInterrupted(at: .vault(location), defaults: world.defaults)
    #expect(world.defaults.string(forKey: OnboardingAnswer.key) == "local")
    try await LibraryBench.until { !FileManager.default.fileExists(atPath: left.path(percentEncoded: false)) }
    #expect(FileManager.default.fileExists(atPath: location.databaseURL.path(percentEncoded: false)))
    try new.store.close()
    await world.end()
  }

  @Test("should not leave the backups of a deleted workspace beside the one that follows")
  func shouldEndADeletionStoppedBeforeTheBackups() async throws {
    let world = try WorkspaceWorld(syncs: false)
    let workspace = try await world.open()
    await world.holder.close()
    try workspace.store.close()
    let folders = WorkspaceFolders(world.location)
    try folders.setAside()
    // The app stopped before they were set aside too, or one was still being written.
    let backups = world.location.directory.appending(path: "Default.backups", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    try Data("Diary".utf8).write(to: backups.appending(path: "Monday.shadowfolio"))

    WorkspaceDeletion.endInterrupted(at: .vault(world.location), defaults: world.defaults)
    #expect(!FileManager.default.fileExists(atPath: backups.path(percentEncoded: false)))
    let kept = { try FileManager.default.contentsOfDirectory(atPath: world.location.directory.path(percentEncoded: false)) }
    try await LibraryBench.until { (try? kept())?.isEmpty == true }
    await world.end()
  }

  @Test("should not be offered for a workspace that is not the owner's")
  func shouldBeOfferedToTheOwnerAlone() throws {
    let sync = SyncRuntimes(identity: .folio, factory: nil)
    let deletion = WorkspaceDeletion(vault: .live(), sync: sync, holder: FolioServicesHolder(sync: sync), defaults: try LibraryBench.defaults()) {}
    #expect(!deletion.isOffered)
  }

  @Test("should be complete only with both statements and the word")
  func shouldNeedEveryStep() {
    var draft = DeletionDraft()
    draft.typed = " delete "
    #expect(!draft.isComplete(word: "DELETE"))
    draft.set(.gone, true)
    #expect(!draft.isComplete(word: "DELETE"))
    draft.set(.others, true)
    #expect(draft.isComplete(word: "DELETE"))
    draft.typed = "delet"
    #expect(!draft.isComplete(word: "DELETE"))
    draft.typed = "DELETE"
    draft.set(.gone, false)
    #expect(!draft.isComplete(word: "DELETE"))
  }
}
