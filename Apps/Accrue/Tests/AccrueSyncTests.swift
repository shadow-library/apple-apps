import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import SwiftUI
import Testing

@testable import Accrue

@MainActor
struct AccrueSyncWorld {
  static let device = ReplicaDevice(name: "Test Phone", platform: "iOS", appVersion: "1.0")

  let directory: URL
  let storage: InMemoryStorageProvider
  let store: VaultStore
  let runtimes: SyncRuntimes
  let clock = TrustedClock()

  init() throws {
    directory = FileManager.default.temporaryDirectory.appending(path: "AccrueSyncTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let storage = InMemoryStorageProvider(classPolicy: .iCloud)
    self.storage = storage
    let keychain = InMemoryKeychain().device("phone")
    let secure = SyncSecureStores(
      ring: keychain.store(service: "com.shadow.apps.accrue.sync", scope: .synced),
      credentials: keychain.store(service: "com.shadow.apps.accrue.sync.credentials", scope: .synced),
      marker: keychain.store(service: "com.shadow.apps.accrue.sync.device", scope: .device),
      tokens: keychain.store(service: "com.shadow.apps.accrue.sync.tokens", scope: .device))
    let locations = try SyncLocationStore(
      url: directory.appending(path: "Sync/location.json"), outside: [directory.appending(path: "Vaults/Default", directoryHint: .isDirectory)])
    store = try AccrueStore.openInMemory(wallClock: SyncEngine.wallClock(preferring: clock))
    runtimes = SyncRuntimes(identity: .accrue) { synced, trustedClock in
      let environment = SyncStartupEnvironment(
        locationStore: locations, stores: secure, provider: { _ in storage }, hasUnlockedSinceBoot: { true })
      return SyncRuntime(
        environment: environment, store: synced.store, device: Self.device, trustedClock: trustedClock, configuration: synced.configuration,
        wallClock: SyncEngine.wallClock(preferring: trustedClock))
    }
  }

  var settings: SyncProviderSettings { .localFolder(SyncLocalFolderSettings(url: directory.appending(path: "Storage", directoryHint: .isDirectory))) }

  func attach() async throws {
    await runtimes.phaseChanged(.active)
    await runtimes.launch(Self.vault(store), trustedClock: clock)
    let runtime = try #require(runtimes.runtime)
    #expect(try await runtime.attach(settings, choice: .create).canSync)
    try await TestClock.until("the main store is up to date") { try await Self.isUploaded(store) && runtimes.status == .upToDate }
  }

  static func vault(_ store: VaultStore) -> SyncedVault {
    SyncedVault(primary: store, schemaFloor: AccrueSchema.syncFloor)
  }

  func remove() {
    try? FileManager.default.removeItem(at: directory)
  }

  static func isUploaded(_ store: VaultStore) async throws -> Bool {
    try await store.pendingChanges(limit: 1).isEmpty
  }
}

@MainActor
@Suite("Shadow Accrue sync", TestTimeLimit.standard)
struct AccrueSyncTests {
  @Test("should declare a schema floor this build reads and no route beside its one store")
  func declaresTheFloor() throws {
    let vault = AccrueSyncWorld.vault(try AccrueStore.openInMemory())
    #expect(vault.schemaFloor == AccrueSchema.syncFloor)
    #expect(AccrueSchema.syncFloor <= AccrueSchema.version, "a floor above this build would stop it for good")
    #expect(vault.declaredRoutes.isEmpty)
  }

  @Test("should send the whole vault to storage that holds only general records, and later writes after it")
  func syncsTheVault() async throws {
    let world = try AccrueSyncWorld()
    defer { world.remove() }
    let euro = try #require(CurrencyCode("EUR"))
    try await world.store.write { transaction in _ = try AccountSettingsRecord(timeZone: nil).create(in: &transaction) }

    try await world.attach()
    #expect(world.runtimes.syncingRoutes.isEmpty)
    #expect(try await !world.storage.listAll(prefix: VaultPath.replicasPrefix).filter { $0.key.rawValue.contains("/seg/") }.isEmpty)

    try await world.store.write { transaction in
      _ = try BudgetEdits.create(BudgetDraft(currency: euro, period: .monthly), id: MoneyFixture.main, today: TestClock.day0, in: &transaction)
    }
    try await TestClock.until("the later write is uploaded") { try await AccrueSyncWorld.isUploaded(world.store) }
    await world.runtimes.shutDown()
  }
}
