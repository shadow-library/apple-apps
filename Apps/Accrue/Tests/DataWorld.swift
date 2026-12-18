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
final class DataWorld {
  nonisolated static let day = LocalDate(isoString: "2026-11-20")!
  nonisolated static let amountMinor: Int64 = 9_007_199_254_740_993
  nonisolated static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46])

  let directory: URL
  let location: AccrueVaultLocation
  let vault: AccrueVaultModel
  let storage = InMemoryStorageProvider(classPolicy: .unrestricted)
  let locations: SyncLocationStore
  let runtimes: SyncRuntimes
  let notifications = FakeReminderNotifications()
  let reminders: ReminderScheduler
  let rates: AccrueRates
  let insights: AccrueInsights
  let closer = BudgetPeriodCloser()
  let suite: String
  let defaults: UserDefaults
  let exports: AccrueExports
  private(set) var vaultChanges = 0

  init() throws {
    directory = FileManager.default.temporaryDirectory.appending(path: "AccrueDataTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let location = AccrueVaultLocation.vault(try AccrueVault(directory: directory.appending(path: "Vaults", directoryHint: .isDirectory)))
    self.location = location
    vault = AccrueVaultModel(
      open: { wallClock throws(VaultOpenError) in
        do throws(AccrueVaultOpenError) {
          return try await AccrueVaultOpener.open(location, clock: AccrueClock(now: wallClock, deviceZone: { TestClock.utc }))
        } catch {
          throw error.vaultOpenError
        }
      }, hasUnlockedSinceBoot: { true })
    let storage = storage
    let keychain = InMemoryKeychain().device("phone")
    let secure = SyncSecureStores(
      ring: keychain.store(service: "com.shadow.apps.accrue.sync", scope: .synced),
      credentials: keychain.store(service: "com.shadow.apps.accrue.sync.credentials", scope: .synced),
      marker: keychain.store(service: "com.shadow.apps.accrue.sync.device", scope: .device),
      tokens: keychain.store(service: "com.shadow.apps.accrue.sync.tokens", scope: .device))
    let locations = try SyncLocationStore(url: directory.appending(path: "Sync/location.json"), outside: [directory.appending(path: "Vaults", directoryHint: .isDirectory)])
    self.locations = locations
    runtimes = SyncRuntimes(identity: .accrue) { synced, trustedClock in
      let environment = SyncStartupEnvironment(
        locationStore: locations, stores: secure, provider: { _ in storage }, hasUnlockedSinceBoot: { true })
      return SyncRuntime(
        environment: environment, store: synced.store, device: AccrueSyncWorld.device, trustedClock: trustedClock, configuration: synced.configuration,
        wallClock: SyncEngine.wallClock(preferring: trustedClock))
    }
    suite = "AccrueDataTests-\(UUID().uuidString)"
    defaults = try #require(UserDefaults(suiteName: suite))
    reminders = ReminderScheduler(notifications: notifications, setting: ReminderDeviceSetting(defaults: defaults, remindsByDefault: true), restartOn: [])
    rates = AccrueRates(client: RecordingRatesClient(), setting: RatesDeviceSetting(defaults: defaults))
    insights = AccrueInsights(ai: AIServices.accrue(defaults: defaults), trustedClock: nil)
    exports = AccrueExports(directory: directory.appending(path: "Exports", directoryHint: .isDirectory))
  }

  func deletion(location: (@Sendable () throws(AccrueVaultOpenError) -> AccrueVaultLocation)? = nil) -> AccrueVaultDeletion {
    let fixed = self.location
    return AccrueVaultDeletion(
      vault: vault, sync: runtimes, reminders: reminders, insights: insights, rates: rates, closer: closer, location: location ?? { fixed }, defaults: defaults,
      exports: exports
    ) { [weak self] in await self?.vaultChanged() }
  }

  func open() async throws -> AccrueOpenedVault {
    await vault.open()
    return try #require(vault.opened)
  }

  func vaultChanged() async {
    vaultChanges += 1
    reminders.follow(vault.opened)
    guard let opened = vault.opened else { return }
    await runtimes.launch(AccrueSyncWorld.vault(opened.store), trustedClock: vault.trustedClock)
  }

  func attach(_ opened: AccrueOpenedVault) async throws {
    await runtimes.phaseChanged(.active)
    await runtimes.launch(AccrueSyncWorld.vault(opened.store), trustedClock: vault.trustedClock)
    let runtime = try #require(runtimes.runtime)
    let settings = SyncProviderSettings.localFolder(SyncLocalFolderSettings(url: directory.appending(path: "Storage", directoryHint: .isDirectory)))
    #expect(try await runtime.attach(settings, choice: .create).canSync)
    try await TestClock.until("the store is uploaded") {
      guard runtimes.status == .upToDate else { return false }
      return try await AccrueSyncWorld.isUploaded(opened.store)
    }
  }

  @discardableResult
  func fill(_ opened: AccrueOpenedVault) async throws -> Fill {
    let store = opened.store
    let held = try await VaultBlobs(store: store).put(Self.jpeg)
    let heldBlob = try #require(BlobName(held.description))
    let missingBlob = try #require(BlobName(String(repeating: "ab", count: 32)))
    let expense = UUID()
    let removed = UUID()
    let receipts = (held: UUID(), missing: UUID())
    let refunds = (first: UUID(), second: UUID())
    let jpy = try #require(CurrencyCode("JPY"))
    let category = try #require(CategoryKey("food"))
    try await store.write { transaction in
      _ = try ExpenseRecord(id: expense, amountMinor: Self.amountMinor, currency: jpy, occurredOn: Self.day, category: category, loggedAtMillis: 1).create(in: &transaction)
      _ = try ExpenseRecord(id: removed, amountMinor: 5, currency: jpy, occurredOn: Self.day, category: category, loggedAtMillis: 2).create(in: &transaction)
      _ = try ExpenseRecord.remove(ExpenseRecord.ref(removed), in: &transaction)
      for (id, left) in [(refunds.first, Self.amountMinor + 1), (refunds.second, Self.amountMinor)] {
        try ExpenseChangeRecord(id: id, expense: expense, atMillis: 3, changes: [.amount(from: left + 1, to: left)], reason: .known(.refund)).append(in: &transaction)
      }
      _ = try ReceiptRecord(id: receipts.held, blob: heldBlob, contentType: "image/jpeg", byteCount: Self.jpeg.count).create(in: &transaction)
      _ = try ReceiptRecord(id: receipts.missing, blob: missingBlob, contentType: "image/png", byteCount: 2048).create(in: &transaction)
    }
    return Fill(expense: expense, removedExpense: removed, refunds: [refunds.first, refunds.second], heldBlob: held)
  }

  struct Fill {
    let expense: UUID
    let removedExpense: UUID
    let refunds: [UUID]
    let heldBlob: BlobID
  }

  func lock(_ folder: String) throws {
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.appending(path: folder).path(percentEncoded: false))
  }

  func remove() {
    for folder in ["Sync", "Vaults"] {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.appending(path: folder).path(percentEncoded: false))
    }
    try? vault.opened?.store.close()
    UserDefaults.standard.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
  }
}
