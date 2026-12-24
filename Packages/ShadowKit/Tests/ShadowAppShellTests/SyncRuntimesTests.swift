import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import SwiftUI
import Synchronization
import Testing

@testable import ShadowAppShell

/// A sync world on one device: its files under a temporary directory, its keychain in memory and a local folder as the storage.
@MainActor
struct SyncWorld {
  nonisolated static let device = ReplicaDevice(name: "Test Mac", platform: "macOS", appVersion: "1.0")

  let directory: URL
  let folder: URL
  let wiring: SyncWiring
  let provider: CountingProvider

  /// `storage` shares one storage folder between worlds; `stores` replaces the in-memory keychain of `keychain`; `directory` is an earlier world's, for the same device's next
  /// launch; `signIn` answers for the drives of `registrations`.
  init(
    cloudKit: CloudKitAccess? = nil, attachesICloudOnFirstUse: Bool = true, keychain: InMemoryKeychain.Device = InMemoryKeychain().device("mac"), directory: URL? = nil,
    storage: URL? = nil, stores: SyncSecureStores? = nil, registrations: SyncProviderRegistrations = .none, s3Transport: StubHTTPTransport? = nil, signIn: FakeSignIn? = nil
  ) throws {
    let directory =
      directory ?? FileManager.default.temporaryDirectory.appending(path: "ShadowAppShellSyncTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    self.directory = directory
    folder = storage ?? directory.appending(path: "Storage", directoryHint: .isDirectory)
    let support = directory.appending(path: "Application Support", directoryHint: .isDirectory)
    let paths = SyncPaths(
      applicationSupport: support, bundleIdentifier: "com.shadow.apps.shelltest.tests",
      vaultDirectory: support.appending(path: "com.shadow.apps.shelltest.tests/Vaults/Default", directoryHint: .isDirectory))
    let stores =
      stores
      ?? SyncSecureStores(
        ring: keychain.store(service: "\(AppIdentity.fixture.id).sync", scope: .synced),
        credentials: keychain.store(service: "\(AppIdentity.fixture.id).sync.credentials", scope: .synced),
        marker: keychain.store(service: "\(AppIdentity.fixture.id).sync.device", scope: .device),
        tokens: keychain.store(service: "\(AppIdentity.fixture.id).sync.tokens", scope: .device))
    wiring = SyncWiring(
      identity: .fixture, paths: paths, stores: stores, cloudKit: cloudKit, attachesICloudOnFirstUse: attachesICloudOnFirstUse, registrations: registrations,
      device: Self.device, s3Transport: s3Transport ?? StubHTTPTransport { _ in throw URLError(.notConnectedToInternet) }, driveTransport: signIn ?? FakeSignIn(),
      awaitVaultConfirmation: {})
    provider = try CountingProvider(root: folder)
  }

  var settings: SyncProviderSettings { .localFolder(SyncLocalFolderSettings(url: folder)) }

  /// Runtimes whose local folder is counted; every other provider comes from the app's own wiring.
  func runtimes(
    background: @escaping SyncBackgroundWork.Runner = SyncBackgroundWork.system, activationInterval: Duration = .seconds(60), policy: SyncSchedulePolicy = .init()
  ) -> SyncRuntimes {
    let (wiring, provider, folder) = (wiring, provider, folder)
    return SyncRuntimes(
      identity: .fixture,
      factory: { synced, trustedClock in
        guard var environment = try? wiring.environment() else { return nil }
        environment.route = synced.route
        environment.routedStores = synced.routedBeside
        environment.provider = { settings throws(StorageError) in
          if case .localFolder(let local) = settings, local.path == SyncLocalFolderSettings(url: folder).path { return provider }
          return try wiring.provider(for: settings)
        }
        return SyncRuntime(
          environment: environment, store: synced.store, device: wiring.device, trustedClock: trustedClock, configuration: synced.configuration, policy: policy,
          wallClock: SyncEngine.wallClock(preferring: trustedClock))
      }, background: background, activationInterval: activationInterval)
  }

  func remove() {
    try? FileManager.default.removeItem(at: directory)
  }

  static func openStore() throws -> (VaultStore, TrustedClock) {
    let clock = TrustedClock()
    return (try ShellStore.open(wallClock: SyncEngine.wallClock(preferring: clock)), clock)
  }

  static func writeNote(_ title: String, in store: VaultStore) async throws {
    try await ShellStore.writeNote(title, in: store)
  }

  /// Well inside the 45 s download poll, so a change seen here came from the trigger under test.
  static func until(_ what: String, within limit: Duration = .seconds(10), _ condition: @MainActor () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + limit
    while ContinuousClock.now < deadline {
      if try await condition() { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("timed out waiting: \(what)")
  }

  static func isUploaded(_ store: VaultStore) async throws -> Bool {
    try await store.pendingChanges(limit: 1).isEmpty
  }
}

/// A local folder that counts its listings, which every catch-up and download makes.
nonisolated final class CountingProvider: StorageProvider {
  let inner: LocalFolderProvider
  private let lists = Mutex(0)

  init(root: URL) throws {
    inner = try LocalFolderProvider(root: root)
  }

  var capabilities: StorageCapabilities { inner.capabilities }
  var listings: Int { lists.withLock(\.self) }

  func list(prefix: String, after cursor: ListCursor?) async throws(StorageError) -> ListPage {
    lists.withLock { $0 += 1 }
    return try await inner.list(prefix: prefix, after: cursor)
  }

  func get(_ key: ObjectKey) async throws(StorageError) -> Data { try await inner.get(key) }

  func put(_ key: ObjectKey, data: Data, condition: PutCondition) async throws(StorageError) -> PutReceipt {
    try await inner.put(key, data: data, condition: condition)
  }

  func delete(_ keys: [ObjectKey]) async throws(StorageError) { try await inner.delete(keys) }

  func changeNotices() -> AsyncStream<Void> { inner.changeNotices() }

  func segments() async throws -> [ObjectKey] {
    try await inner.list(prefix: VaultPath.replicasPrefix, after: nil).objects.map(\.key).filter { $0.rawValue.contains("/seg/") }
  }
}

@MainActor
final class BackgroundTasks {
  private(set) var names: [String] = []

  var runner: SyncBackgroundWork.Runner {
    { name, work in
      self.names.append(name)
      await work()
    }
  }
}

@MainActor
@Suite("Sync runtimes", TestTimeLimit.standard)
struct SyncRuntimesTests {
  private static func attached(_ world: SyncWorld, _ runtimes: SyncRuntimes) async throws -> (VaultStore, SyncRuntime) {
    let (store, clock) = try SyncWorld.openStore()
    await runtimes.phaseChanged(.active)
    await runtimes.launch(store, trustedClock: clock)
    let runtime = try #require(runtimes.runtime)
    #expect(try await runtime.attach(world.settings, choice: .create).canSync)
    try await SyncWorld.until("the attached vault is up to date") { runtimes.status == .upToDate }
    await runtime.changeNotice()
    try await SyncWorld.until("the runs that attaching asked for are done") { runtimes.status == .upToDate }
    return (store, runtime)
  }

  @Test func shouldLaunchOneRuntimeThatStaysOffAndTouchesNothingWhileNoLocationIsAttached() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes()
    let (store, clock) = try SyncWorld.openStore()

    await runtimes.launch(store, trustedClock: clock)
    let runtime = try #require(runtimes.runtime)
    await runtimes.launch(store, trustedClock: clock)

    #expect(runtimes.runtime === runtime)
    #expect(await runtime.currentPhase == .detached)
    #expect(runtimes.status == .off)
    try await SyncWorld.writeNote("Ashfall", in: store)
    try await Task.sleep(for: .milliseconds(300))
    #expect(world.provider.listings == 0)
    #expect(try await world.provider.segments().isEmpty)
    await runtimes.shutDown()
  }

  @Test func shouldUploadACommittedLocalWriteToTheAttachedFolder() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes()
    let (store, _) = try await Self.attached(world, runtimes)
    let before = try await world.provider.segments().count

    try await SyncWorld.writeNote("Ashfall", in: store)

    try await SyncWorld.until("the write shows as syncing") { runtimes.status == .syncing }
    try await SyncWorld.until("the write is uploaded") { try await SyncWorld.isUploaded(store) && runtimes.status == .upToDate }
    #expect(try await world.provider.segments().count > before)
    await runtimes.shutDown()
  }

  @Test(arguments: [false, true])
  func shouldRaiseThePrimarysSchemaFloorOnlyForAVaultThatDeclaresOne(raises: Bool) async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes()
    let (store, clock) = try SyncWorld.openStore()
    await runtimes.phaseChanged(.active)
    if raises {
      await runtimes.launch(SyncedVault(primary: store, schemaFloor: store.registry.version - 1), trustedClock: clock)
    } else {
      await runtimes.launch(store, trustedClock: clock)
    }
    let runtime = try #require(runtimes.runtime)
    #expect(try await runtime.attach(world.settings, choice: .create).canSync)

    try await SyncWorld.writeNote("Ashfall", in: store)

    try await SyncWorld.until("the write is uploaded") { try await SyncWorld.isUploaded(store) && runtimes.status == .upToDate }
    let floor = try await store.read { transaction in try ReplicaDirectory.read(in: transaction).minimumSchema }
    #expect(floor == (raises ? store.registry.version - 1 : nil), "the declared floor, not the registry version")
    await runtimes.shutDown()
  }

  @Test func shouldSendWhatIsLeftInsideABackgroundTaskWhenTheAppGoesToTheBackground() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let tasks = BackgroundTasks()
    let runtimes = world.runtimes(background: tasks.runner)
    let (store, runtime) = try await Self.attached(world, runtimes)
    try await SyncWorld.writeNote("Ashfall", in: store)
    try await SyncWorld.until("the write reaches the runtime") { runtime.status == .syncing }

    await runtimes.phaseChanged(.background)

    #expect(tasks.names == ["sync-final-upload"])
    #expect(try await SyncWorld.isUploaded(store))
    await runtimes.shutDown()
  }

  @Test func shouldShutTheRuntimeDownWhenAnotherVaultOpensOrTheVaultCloses() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes()
    let (first, _) = try await Self.attached(world, runtimes)
    let replaced = try #require(runtimes.runtime)
    let (second, clock) = try SyncWorld.openStore()

    await runtimes.launch(second, trustedClock: clock)

    let current = try #require(runtimes.runtime)
    #expect(current !== replaced)
    var updates = replaced.statusUpdates().makeAsyncIterator()
    _ = await updates.next()
    #expect(await updates.next() == nil)
    try await SyncWorld.until("the new vault joins the folder and is up to date") { runtimes.status == .upToDate }
    try await SyncWorld.writeNote("Written in the closed vault", in: first)
    try await Task.sleep(for: .milliseconds(300))
    #expect(try await !SyncWorld.isUploaded(first))

    await runtimes.shutDown()

    #expect(runtimes.runtime == nil)
    #expect(runtimes.status == .off)
  }

  @Test func shouldCountAMacActivationAsAForegroundAtMostOncePerInterval() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes(activationInterval: .seconds(60))
    _ = try await Self.attached(world, runtimes)
    let start = ContinuousClock.now
    await runtimes.activated(at: start + .seconds(61))
    let afterFirst = world.provider.listings

    await runtimes.activated(at: start + .seconds(90))
    try await Task.sleep(for: .milliseconds(300))
    #expect(world.provider.listings == afterFirst)

    await runtimes.activated(at: start + .seconds(122))
    #expect(world.provider.listings > afterFirst)
    await runtimes.shutDown()
  }

  @Test func shouldAnswerASilentPushOnlyWhileAVaultSyncs() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes()
    #expect(await !runtimes.changeNotice())

    _ = try await Self.attached(world, runtimes)
    let before = world.provider.listings

    #expect(await runtimes.changeNotice())
    #expect(world.provider.listings > before)
    await runtimes.shutDown()
  }

  @Test func shouldSayWhetherTheVaultHoldsWhatItsStorageDoes() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes()
    #expect(await runtimes.freshness() == .behind, "nothing is known before the launch")
    let (store, clock) = try SyncWorld.openStore()
    await runtimes.phaseChanged(.active)
    await runtimes.launch(store, trustedClock: clock)
    #expect(await runtimes.freshness() == .current(isTimeTrusted: false))
    #expect(world.provider.listings == 0)

    let runtime = try #require(runtimes.runtime)
    #expect(try await runtime.attach(world.settings, choice: .create).canSync)
    #expect(await runtimes.freshness() == .current(isTimeTrusted: false))
    let before = world.provider.listings
    clock.record(serverDate: .now)
    #expect(await runtimes.freshness() == .current(isTimeTrusted: true))
    #expect(world.provider.listings > before)

    await runtimes.shutDown()
    #expect(await runtimes.freshness() == .behind)
  }

  @Test func shouldNameAReplicaFromTheVaultsReplicaDirectoryAndLeaveAnUnknownOneOut() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let runtimes = world.runtimes()
    let (store, _) = try await Self.attached(world, runtimes)
    let stranger = ReplicaID(UUID())

    let names = await SyncRuntimes.deviceNames(for: [store.replica, stranger], in: store)

    #expect(names == [store.replica: SyncWorld.device.name])
    #expect(await SyncRuntimes.deviceNames(for: [], in: store).isEmpty)
    await runtimes.shutDown()
  }

  #if os(macOS)
    @Test func shouldKeepPollingWithNoWindowWhileTheMacRunsTheVaultsJobs() async throws {
      let world = try SyncWorld()
      defer { world.remove() }
      let tasks = BackgroundTasks()
      let runtimes = world.runtimes(background: tasks.runner, policy: SyncSchedulePolicy(pollInterval: .milliseconds(100)))
      _ = try await Self.attached(world, runtimes)
      await runtimes.keepInFront(true)

      await runtimes.phaseChanged(.background)

      #expect(tasks.names.isEmpty)
      let kept = world.provider.listings
      try await SyncWorld.until("a poll lists the storage with no window") { world.provider.listings > kept + 1 }

      await runtimes.keepInFront(false)

      #expect(tasks.names == ["sync-final-upload"])
      try await Task.sleep(for: .milliseconds(100))
      let stopped = world.provider.listings
      try await Task.sleep(for: .milliseconds(400))
      #expect(world.provider.listings == stopped)
      await runtimes.shutDown()
    }

    @Test func shouldPollOnceKeptInFrontEvenIfNoWindowEverCameToTheFront() async throws {
      let world = try SyncWorld()
      defer { world.remove() }
      let runtimes = world.runtimes(policy: SyncSchedulePolicy(pollInterval: .milliseconds(100)))
      let (store, clock) = try SyncWorld.openStore()
      await runtimes.keepInFront(true)
      await runtimes.launch(store, trustedClock: clock)
      let runtime = try #require(runtimes.runtime)
      #expect(try await runtime.attach(world.settings, choice: .create).canSync)
      try await SyncWorld.until("the attached vault is up to date") { runtimes.status == .upToDate }
      let attached = world.provider.listings

      try await SyncWorld.until("a poll lists the storage") { world.provider.listings > attached + 1 }
      await runtimes.shutDown()
    }
  #endif

  @Test func shouldSyncNothingWithoutAFactory() async throws {
    let runtimes = SyncRuntimes(identity: .fixture, factory: nil)
    let (store, clock) = try SyncWorld.openStore()

    await runtimes.launch(store, trustedClock: clock)
    await runtimes.phaseChanged(.active)

    #expect(runtimes.isInert, "nothing can bring the vault data")
    #expect(runtimes.runtime == nil)
    #expect(runtimes.status == .off)
    #expect(await !runtimes.changeNotice())
  }

  @Test func shouldNotCountSyncThatCannotRunHereAsInert() async throws {
    let runtimes = SyncRuntimes(identity: .fixture) { _, _ in nil }
    let (store, clock) = try SyncWorld.openStore()

    await runtimes.launch(store, trustedClock: clock)

    #expect(!runtimes.isInert, "a saved location it cannot read may still hold the vault")
    #expect(runtimes.runtime == nil && !runtimes.hasStarted)
    #expect(runtimes.status == .off)
  }
}
