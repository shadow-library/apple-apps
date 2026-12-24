import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Synchronization
import Testing

@testable import Folio

/// A workspace whose day the test turns, with the storage it can be attached to in memory.
@MainActor
private final class UpkeepWorld {
  private final class Clock: Sendable {
    let now = Mutex(Date(timeIntervalSince1970: 1_790_000_000))
  }

  let workspace: FolioWorkspace
  let storage = FaultInjectingStorageProvider(wrapping: InMemoryStorageProvider(classPolicy: .iCloud), seed: 1, plan: FaultPlan(transientFailure: 1))
  let sync: SyncRuntimes
  var isCaughtUp = false
  private let clock: Clock
  private let directory = FileManager.default.temporaryDirectory.appending(path: "FolioUpkeepTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  init() throws {
    let clock = Clock()
    self.clock = clock
    workspace = FolioWorkspace(try FolioStore.openInMemory(), clock: { clock.now.withLock { $0 } }, zone: { .gmt })
    storage.setFaultsEnabled(false)
    let keychain = InMemoryKeychain().device("mac")
    let secure = SyncSecureStores(
      ring: keychain.store(service: "ring", scope: .synced), credentials: keychain.store(service: "credentials", scope: .synced),
      marker: keychain.store(service: "marker", scope: .device), tokens: keychain.store(service: "tokens", scope: .device))
    let locations = try SyncLocationStore(url: directory.appending(path: "Sync/location.json"), outside: [directory.appending(path: "Vault", directoryHint: .isDirectory)])
    sync = SyncRuntimes(identity: .folio) { [storage] synced, trustedClock in
      SyncRuntime(
        environment: SyncStartupEnvironment(locationStore: locations, stores: secure, provider: { _ in storage }, hasUnlockedSinceBoot: { true }), store: synced.store,
        device: ReplicaDevice(name: "Test Mac", platform: "macOS", appVersion: "1.0"), trustedClock: trustedClock, configuration: synced.configuration)
    }
  }

  deinit { try? FileManager.default.removeItem(at: directory) }

  func advance(days: Int) { clock.now.withLock { $0 += TimeInterval(days) * 86_400 } }

  func launch() async { await sync.launch(SyncedVault(primary: workspace.store, schemaFloor: FolioSchema.syncFloor), trustedClock: TrustedClock()) }

  func attach() async throws {
    let settings = SyncProviderSettings.localFolder(SyncLocalFolderSettings(url: directory.appending(path: "Storage", directoryHint: .isDirectory)))
    _ = try await #require(sync.runtime).attach(settings, choice: .create)
  }

  func trashPage() async throws -> PageID {
    let writes = PageWrites(workspace)
    let page = try await writes.createPage(PageDraft(title: "Old")).page
    try await writes.trash([page])
    advance(days: 31)
    return page
  }

  func has(_ page: PageID) async throws -> Bool { try await workspace.read { try $0.page(page) != nil } }
}

@Suite("Upkeep", TestTimeLimit.quick)
@MainActor
struct UpkeepRunnerTests {
  @Test func shouldHoldTheStepsUntilTheyAreBegun() async throws {
    let world = try UpkeepWorld()
    let runner = UpkeepRunner(workspace: world.workspace) { true }
    defer { runner.stop() }
    runner.beginSteps()
    runner.start()
    runner.runIfDue()
    #expect(!runner.status.isRunning && runner.status.lastRun == nil)
    runner.beginSteps()
    try await LibraryBench.until { runner.status.lastRun != nil }
  }

  @Test func shouldDeleteForGoodOnlyOnceCaughtUp() async throws {
    let world = try UpkeepWorld()
    let page = try await world.trashPage()
    let runner = UpkeepRunner(workspace: world.workspace) { world.isCaughtUp }
    defer { runner.stop() }
    runner.start()
    runner.beginSteps()
    try await LibraryBench.until { runner.status.lastRun != nil }
    #expect(try await world.has(page))
    world.isCaughtUp = true
    runner.runIfDue()
    try await LibraryBench.until { try await !world.has(page) }
  }

  @Test func shouldMakeTheRecurringPageOfADayThatBeginsWhileTheAppIsOpen() async throws {
    let world = try UpkeepWorld()
    let services = LibraryServices.make(world.workspace, defaults: try LibraryBench.defaults())
    let templates = TemplateWrites(world.workspace)
    let template = try await templates.create(.page, named: "Daily")
    try await templates.setRecurrence(RecurrenceRule(.daily, start: world.workspace.moment().today), of: template.id)
    func pages() async throws -> Int { try await world.workspace.read { try $0.pages(in: .workspace).count } }
    services.start()
    services.upkeep.beginSteps()
    try await LibraryBench.until { try await pages() == 1 && !services.upkeep.status.isRunning }
    world.advance(days: 1)
    services.day.refresh()
    try await LibraryBench.until { try await pages() == 2 }
    await services.stop()
  }

  @Test func shouldBeCaughtUpWithoutStorageAndOnceASyncRanThrough() async throws {
    let world = try UpkeepWorld()
    #expect(await !world.sync.catchUp(), "nothing is known before the launch")
    await world.launch()
    #expect(await world.sync.catchUp(), "no storage is attached")
    try await world.attach()
    #expect(await world.sync.catchUp())
    world.storage.setFaultsEnabled(true)
    #expect(await !world.sync.catchUp(), "what other devices changed could not be read")
    await world.sync.shutDown()
  }

  @Test func shouldNotCountASyncThatLeftSomethingOut() throws {
    let ready = SyncPhase.vault(.ready(vault: try #require(VaultID("vault"))))
    #expect(SyncRuntimes.isCaughtUp(ready, .upToDate, ranThrough: true) && !SyncRuntimes.isCaughtUp(ready, .upToDate, ranThrough: false))
    #expect(SyncRuntimes.isCaughtUp(ready, .attentionNeeded(.deleteRefused), ranThrough: true))
    #expect(!SyncRuntimes.isCaughtUp(ready, .attentionNeeded(.keysMissing(replicas: [])), ranThrough: true))
    #expect(!SyncRuntimes.isCaughtUp(ready, .attentionNeeded(.quotaFull), ranThrough: true))
    #expect(!SyncRuntimes.isCaughtUp(.accountUnavailable, .attentionNeeded(.accountUnavailable), ranThrough: true))
    #expect(!SyncRuntimes.isCaughtUp(nil, .off, ranThrough: true))
  }
}
