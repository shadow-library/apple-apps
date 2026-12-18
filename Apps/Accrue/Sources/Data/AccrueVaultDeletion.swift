import AccrueCore
import Foundation
import OSLog
import Observation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSyncRuntime

nonisolated enum VaultDeletionError: ShadowError, Equatable {
  case notOpen
  case locationUnavailable(String)
  case syncNotStopped(SyncStartupError)
  case eraseFailed(String)

  var code: String {
    switch self {
    case .notOpen: "accrue_deletion.not_open"
    case .locationUnavailable: "accrue_deletion.location_unavailable"
    case .syncNotStopped(let error): error.code
    case .eraseFailed: "accrue_deletion.erase_failed"
    }
  }

  var errorDescription: String? {
    switch self {
    case .notOpen: "the vault is not open"
    case .locationUnavailable(let reason), .eraseFailed(let reason): reason
    case .syncNotStopped(let error): error.errorDescription
    }
  }
}

/// Deletes the vault on this device and starts it again empty, so the app returns to onboarding. Sync is turned off first (`SyncRuntime.detach()`,
/// which keeps a later launch from attaching the old location on its own); a failure there erases nothing. What sync already sent stays at its location
/// and on the other devices, since nothing in the sync kernel deletes a vault there, and the keychain keeps the vault's synced keys, which those devices
/// still use.
@MainActor
@Observable
final class AccrueVaultDeletion {
  enum Notice: Equatable {
    case erased
    case incomplete(code: String)
  }

  nonisolated private static var logger: Logger { Logger(subsystem: AppIdentity.accrue.id, category: "deletion") }

  /// What happened once the vault had closed, shown over whatever screen the reopened vault brings up.
  var notice: Notice?

  @ObservationIgnored private let vault: AccrueVaultModel
  @ObservationIgnored private let sync: SyncRuntimes
  @ObservationIgnored private let reminders: ReminderScheduler
  @ObservationIgnored private let insights: AccrueInsights
  @ObservationIgnored private let rates: AccrueRates?
  @ObservationIgnored private let closer: BudgetPeriodCloser?
  @ObservationIgnored private let location: @Sendable () throws(AccrueVaultOpenError) -> AccrueVaultLocation
  @ObservationIgnored private let defaults: AccrueDeviceDefaults
  @ObservationIgnored private let exports: AccrueExports
  @ObservationIgnored private let vaultChanged: @MainActor () async -> Void
  @ObservationIgnored private var running: Task<Result<Void, VaultDeletionError>, Never>?

  init(
    vault: AccrueVaultModel, sync: SyncRuntimes, reminders: ReminderScheduler, insights: AccrueInsights, rates: AccrueRates? = nil, closer: BudgetPeriodCloser? = nil,
    location: @escaping @Sendable () throws(AccrueVaultOpenError) -> AccrueVaultLocation = AccrueVaultOpener.appLocation,
    defaults: UserDefaults = AccrueDeviceDefaults.suite, exports: AccrueExports = .live, vaultChanged: @escaping @MainActor () async -> Void
  ) {
    self.vault = vault
    self.sync = sync
    self.reminders = reminders
    self.insights = insights
    self.rates = rates
    self.closer = closer
    self.location = location
    self.defaults = AccrueDeviceDefaults(defaults: defaults)
    self.exports = exports
    self.vaultChanged = vaultChanged
  }

  /// Throws only when nothing was erased; once the vault has closed the outcome is `notice`. A second call while one runs waits for it.
  func delete() async throws(VaultDeletionError) {
    if let running { return try await running.value.get() }
    let task = Task { await run() }
    running = task
    defer { running = nil }
    try await task.value.get()
  }

  private func run() async -> Result<Void, VaultDeletionError> {
    guard let opened = vault.opened else { return .failure(.notOpen) }
    let store = opened.store
    let location: AccrueVaultLocation
    do {
      location = try self.location()
    } catch {
      return .failure(.locationUnavailable(error.code))
    }
    if let runtime = sync.runtime {
      do {
        try await runtime.detach()
      } catch {
        return .failure(.syncNotStopped(error))
      }
    }
    await sync.shutDown()
    reminders.withdrawAll()
    await insights.follow(nil)
    rates?.follow(nil)
    await closer?.stop()
    do {
      let exports = exports
      let defaults = defaults
      try await vault.reopen { () throws(VaultDeletionError) in
        defer { defaults.forget() }
        try await Self.erase(store, at: location, exports: exports)
      }
      notice = .erased
    } catch {
      Self.logger.error("The vault was not fully erased code=\(error.code, privacy: .public)")
      notice = .incomplete(code: error.code)
    }
    reminders.deviceSettingCleared()
    rates?.deviceSettingCleared()
    await vaultChanged()
    return .success(())
  }

  /// Closes the store so nothing writes to its files while they go, then removes its directory (blobs included) and the waiting archives; reports the
  /// first that stayed. A store something still holds open is removed all the same.
  @concurrent
  private static func erase(_ store: VaultStore, at location: AccrueVaultLocation, exports: AccrueExports) async throws(VaultDeletionError) {
    let fileManager = FileManager.default
    var failure: VaultDeletionError?
    do {
      try store.close()
    } catch {
      logger.notice("The store was still in use as its files went code=\(error.code, privacy: .public)")
    }
    if case .vault(let vault) = location {
      let directory = vault.databaseURL.deletingLastPathComponent()
      if fileManager.fileExists(atPath: directory.path(percentEncoded: false)) {
        do {
          try fileManager.removeItem(at: directory)
        } catch {
          failure = .eraseFailed(error.localizedDescription)
        }
      }
    }
    do {
      try exports.clear(fileManager: fileManager)
    } catch {
      failure = failure ?? .eraseFailed(error.localizedDescription)
    }
    if let failure { throw failure }
  }
}
