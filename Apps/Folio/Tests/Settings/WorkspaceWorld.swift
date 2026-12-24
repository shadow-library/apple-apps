import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import SwiftUI
import Testing

@testable import Folio

/// A workspace on disk with a storage of its own to sync with, as the app has them: the vault model, the services and the runtimes, joined as the app's delegate does.
@MainActor
final class WorkspaceWorld {
  let directory: URL
  let location: FolioVault
  let vault: FolioVaultModel
  let storage: InMemoryStorageProvider
  /// Another storage of the same owner, which `otherSettings` lead to.
  let otherStorage: InMemoryStorageProvider
  let keychain: InMemoryKeychain
  let locations: SyncLocationStore
  let sync: SyncRuntimes
  let holder: FolioServicesHolder
  let defaults: UserDefaults
  private(set) var reopenings = 0
  private let suite: String

  /// With another world given, a further device of the same owner.
  init(syncs: Bool = true, beside other: WorkspaceWorld? = nil, named name: String = "mac") throws {
    directory = FileManager.default.temporaryDirectory.appending(path: "FolioWorldTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let vaults = directory.appending(path: "Vaults", directoryHint: .isDirectory)
    let location = try #require(FolioVault(directory: vaults))
    self.location = location
    vault = FolioVaultModel(
      open: { wallClock throws(VaultOpenError) in try await FolioVaultOpener.open(.vault(location), wallClock: wallClock) }, hasUnlockedSinceBoot: { true })
    let storage = other?.storage ?? InMemoryStorageProvider(classPolicy: .unrestricted)
    self.storage = storage
    let otherStorage = other?.otherStorage ?? InMemoryStorageProvider(classPolicy: .unrestricted)
    self.otherStorage = otherStorage
    let otherSettings = Self.settings(directory, "Other Storage")
    keychain = other?.keychain ?? InMemoryKeychain()
    let name = other == nil ? "phone" : name
    let keychain = keychain.device(name)
    let secure = SyncSecureStores(
      ring: keychain.store(service: "com.shadow.apps.folio.sync", scope: .synced), credentials: keychain.store(service: "com.shadow.apps.folio.sync.credentials", scope: .synced),
      marker: keychain.store(service: "com.shadow.apps.folio.sync.device", scope: .device), tokens: keychain.store(service: "com.shadow.apps.folio.sync.tokens", scope: .device))
    let locations = try SyncLocationStore(url: directory.appending(path: "Sync/location.json"), outside: [vaults])
    self.locations = locations
    sync =
      syncs
      ? SyncRuntimes(identity: .folio) { synced, trustedClock in
        let environment = SyncStartupEnvironment(
          locationStore: locations, stores: secure, provider: { $0 == otherSettings ? otherStorage : storage }, hasUnlockedSinceBoot: { true }, awaitVaultConfirmation: {})
        return SyncRuntime(
          environment: environment, store: synced.store, device: ReplicaDevice(name: name, platform: "Test", appVersion: "1"), trustedClock: trustedClock,
          configuration: synced.configuration,
          wallClock: SyncEngine.wallClock(preferring: trustedClock))
      } : SyncRuntimes(identity: .folio, factory: nil)
    holder = FolioServicesHolder(sync: sync)
    suite = "com.shadow.apps.folio.tests.\(UUID().uuidString)"
    self.defaults = try #require(UserDefaults(suiteName: suite))
  }

  func deletion(setAside: @escaping @Sendable (WorkspaceFolders) throws -> Void = { try $0.setAside() }) -> WorkspaceDeletion {
    let (location, temporary) = (location, temporary)
    return WorkspaceDeletion(
      vault: vault, sync: sync, holder: holder, location: { () throws(VaultOpenError) in .vault(location) }, defaults: defaults, setAside: setAside,
      clearTemporaryFiles: { TransferFolder.clearLeftovers(in: temporary) },
      reopened: { [weak self] in
        self?.reopenings += 1
        await self?.follow()
      })
  }

  @discardableResult
  func open() async throws -> FolioWorkspace {
    await vault.open()
    await follow()
    return try #require(vault.opened)
  }

  func follow() async {
    guard let workspace = vault.opened else { return await holder.close() }
    holder.open(workspace)
    await sync.launch(SyncedVault(primary: workspace.store, schemaFloor: FolioSchema.syncFloor), trustedClock: vault.trustedClock)
  }

  /// Connects the storage. Without its key, which the keychain has not brought yet, a second device can only wait.
  func attach(withKey: Bool = true) async throws {
    await sync.phaseChanged(.active)
    if withKey { keychain.deliver() }
    let runtime = try #require(sync.runtime)
    let settings = Self.settings(directory, "Storage")
    let choice: VaultChoice = if case .found(let id) = try await runtime.discover(settings) { .join(id) } else { .create }
    #expect(try await runtime.attach(settings, choice: choice).canSync == withKey)
    guard withKey else { return }
    await runtime.changeNotice()
    try await LibraryBench.until { sync.status == .upToDate }
  }

  /// In place of the system's, whose files belong to the tests that run beside this one.
  var temporary: URL { directory.appending(path: "Temporary", directoryHint: .isDirectory) }

  var otherSettings: SyncProviderSettings { Self.settings(directory, "Other Storage") }

  private static func settings(_ directory: URL, _ name: String) -> SyncProviderSettings {
    .localFolder(SyncLocalFolderSettings(url: directory.appending(path: name, directoryHint: .isDirectory)))
  }

  static func pages(_ workspace: FolioWorkspace) async throws -> [String] {
    try await workspace.read { try $0.pages(in: .workspace).map(\.title) }
  }

  func end() async {
    await sync.shutDown()
    await holder.close()
    try? vault.opened?.store.close()
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
  }
}
