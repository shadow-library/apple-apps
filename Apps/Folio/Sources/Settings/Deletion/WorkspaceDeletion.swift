import FolioCore
import Foundation
import OSLog
import Observation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSyncRuntime

nonisolated enum WorkspaceDeletionError: ShadowError, Equatable {
  case notOpen
  /// Sync has not looked at its settings yet, so nobody can say whether a storage would bring the workspace back or take the deletion for a change.
  case syncNotReady
  case syncNotStopped(SyncStartupError)

  var code: String {
    switch self {
    case .notOpen: "folio.deletion.not_open"
    case .syncNotReady: "folio.deletion.sync_not_ready"
    case .syncNotStopped(let error): error.code
    }
  }

  var errorDescription: String? {
    switch self {
    case .notOpen: "The workspace is not open."
    case .syncNotReady: "Sync has not started yet."
    case .syncNotStopped(let error): error.errorDescription
    }
  }

  /// In the owner's words.
  var headline: String {
    switch self {
    case .notOpen: String(localized: "Nothing was deleted, since your workspace is not open.", table: "Settings")
    case .syncNotReady: String(localized: "Nothing was deleted. Sync is still getting ready, so try again in a moment.", table: "Settings")
    case .syncNotStopped: String(localized: "Nothing was deleted, since sync could not be turned off.", table: "Settings")
    }
  }
}

/// Deletes the workspace on this device and opens an empty one, so that the app begins again. Sync is turned off first, for good, and a failure there deletes nothing:
/// no storage and no other device ever hears of a deletion. What sync sent stays where it is, and so do its keys in the keychain, which the other devices need.
@MainActor
@Observable
final class WorkspaceDeletion {
  enum Notice: Equatable {
    case deleted
    /// The app has nothing of it any more, but some files could not be removed yet. The next launch tries again.
    case leftovers
    /// The workspace could not be set aside, so all of it is still here. What it synced with is disconnected by then.
    case kept(wasSyncing: Bool)
  }

  nonisolated private static var logger: Logger { Logger(subsystem: AppIdentity.folio.id, category: "deletion") }

  /// What came of it, shown over whatever the app shows by then.
  var notice: Notice?
  /// While it runs nobody else may follow the open workspace.
  private(set) var isRunning = false
  /// Rises when the workspace has gone, for the windows that were opened on something in it.
  private(set) var deletions = 0
  @ObservationIgnored private let vault: FolioVaultModel
  @ObservationIgnored private let sync: SyncRuntimes
  @ObservationIgnored private let holder: FolioServicesHolder
  @ObservationIgnored private let location: () throws(VaultOpenError) -> FolioVaultLocation
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let setAside: @Sendable (WorkspaceFolders) throws -> Void
  @ObservationIgnored private let clearTemporaryFiles: @Sendable () -> Void
  @ObservationIgnored private let reopened: () async -> Void
  @ObservationIgnored private var running: Task<Result<Void, WorkspaceDeletionError>, Never>?

  init(
    vault: FolioVaultModel, sync: SyncRuntimes, holder: FolioServicesHolder,
    location: @escaping () throws(VaultOpenError) -> FolioVaultLocation = WorkspaceDeletion.offeredLocation,
    defaults: UserDefaults = AppDefaults.suite(for: .folio), setAside: @escaping @Sendable (WorkspaceFolders) throws -> Void = { try $0.setAside() },
    clearTemporaryFiles: @escaping @Sendable () -> Void = WorkspaceDeletion.clearTemporaryFiles, reopened: @escaping () async -> Void
  ) {
    self.vault = vault
    self.sync = sync
    self.holder = holder
    self.location = location
    self.defaults = defaults
    self.setAside = setAside
    self.clearTemporaryFiles = clearTemporaryFiles
    self.reopened = reopened
  }

  /// The owner's workspace, and under a UI test none at all, since that run has one of its own.
  nonisolated static func offeredLocation() throws(VaultOpenError) -> FolioVaultLocation {
    #if DEBUG
      if FolioUITestMode.current != nil { return .temporary }
    #endif
    return try FolioVaultOpener.ownerLocation()
  }

  /// Never for a workspace that is not the owner's, as in a test.
  var isOffered: Bool { folders != nil }

  private var folders: WorkspaceFolders? {
    guard case .vault(let vault)? = try? location() else { return nil }
    return WorkspaceFolders(vault)
  }

  /// Throws only when nothing was changed; after that `notice` says how it ended. A second call while one runs waits for it.
  func delete() async throws(WorkspaceDeletionError) {
    if let running { return try await running.value.get() }
    isRunning = true
    let task = Task {
      let result = await run()
      running = nil
      return result
    }
    running = task
    try await task.value.get()
  }

  private func run() async -> Result<Void, WorkspaceDeletionError> {
    defer { isRunning = false }
    guard let workspace = vault.opened, let folders else { return .failure(.notOpen) }
    var wasSyncing = false
    if !sync.isInert {
      guard let runtime = sync.runtime else { return .failure(.syncNotReady) }
      wasSyncing = await runtime.currentPhase != .detached
      do {
        try await runtime.detach()
      } catch {
        return .failure(.syncNotStopped(error))
      }
    }
    await sync.shutDown()
    await holder.close()
    let store = workspace.store
    await vault.reopen { [self, wasSyncing] in
      guard await Self.close(store, then: setAside, folders) else {
        notice = .kept(wasSyncing: wasSyncing)
        return
      }
      deletions += 1
      DeviceChoices.forget(in: defaults)
      notice = await Self.clearAway(folders, with: clearTemporaryFiles) ? .deleted : .leftovers
    }
    isRunning = false
    await reopened()
    return .success(())
  }

  /// A store that something still holds open goes on writing to the files that were set aside.
  @concurrent
  private nonisolated static func close(_ store: VaultStore, then setAside: @Sendable (WorkspaceFolders) throws -> Void, _ folders: WorkspaceFolders) async -> Bool {
    do {
      try store.close()
    } catch {
      logger.notice("The store was still in use as it was set aside code=\(error.code, privacy: .public)")
    }
    do {
      try setAside(folders)
      return true
    } catch {
      logger.error("The workspace could not be set aside code=\((error as NSError).code, privacy: .public)")
      return false
    }
  }

  /// What the app put into the system's temporary folder, copies of attachments and exports among it.
  nonisolated static func clearTemporaryFiles() {
    AttachmentStore.clearLeftovers()
    TransferFolder.clearLeftovers()
    DiagnosticsArchives.clearLeftovers(identity: .folio)
  }

  @concurrent
  private nonisolated static func clearAway(_ folders: WorkspaceFolders, with clearTemporaryFiles: @Sendable () -> Void) async -> Bool {
    clearTemporaryFiles()
    let isRidOfBackups = folders.setBackupsAside()
    return folders.clearAway() && isRidOfBackups
  }

  /// Before the workspace opens, which makes its folder: ends a deletion that was stopped half way, and removes files it could not.
  nonisolated static func endInterrupted(at location: FolioVaultLocation, defaults: UserDefaults = AppDefaults.suite(for: .folio)) {
    guard case .vault(let vault) = location else { return }
    let folders = WorkspaceFolders(vault)
    if folders.wasInterrupted {
      folders.setBackupsAside()
      DeviceChoices.forget(in: defaults)
    }
    Task.detached(priority: .utility) { folders.clearAway() }
  }
}

/// What this device remembers about a workspace in its defaults.
nonisolated enum DeviceChoices {
  /// Everything but how the app looks, which is about the device, and what the shell knows of recovery phrases, by which it notices one that was replaced should the
  /// owner connect the same storage again.
  static func forget(in defaults: UserDefaults) {
    let identity = AppIdentity.folio
    let kept = [AppAppearance.key, identity.recoveryRecipientKeyPrefix, identity.recoveryOfferDeclinedKeyPrefix]
    for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(identity.id + ".") && !kept.contains(where: key.hasPrefix) { defaults.removeObject(forKey: key) }
  }
}
