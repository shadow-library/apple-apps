import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import FolioCore

/// Devices of one owner around one storage. Each has a store on disk, the sync runtime the app uses and its own part of the keychain; only the storage and the
/// keychain themselves are stand-ins. Time stands until a test moves it, so that no device syncs by itself.
final class DeviceWorld: Sendable {
  static let storage = settings("first")
  static let otherStorage = settings("second")

  let time: SharedTime
  let keychain = InMemoryKeychain()
  let devices: [FolioDevice]
  private let directory = FileManager.default.temporaryDirectory.appending(path: "folio-devices-\(UUID().uuidString)", directoryHint: .isDirectory)

  /// `skews` is how many seconds each device's own clock is off. With `foldsSoon`, a device replaces what it sent by a base every hour rather than every month.
  init(
    _ count: Int = 2, seed: UInt64 = 1, plan: FaultPlan = .none, lag: Double = 0, skews: [TimeInterval] = [], foldsSoon: Bool = false, start: Date = TestDesk.start
  ) throws {
    let time = SharedTime(start)
    let (keychain, directory) = (keychain, directory)
    var configuration = SyncConfiguration(schemaFloor: FolioSchema.syncFloor)
    if foldsSoon {
      configuration.compactionFiles = 1
      configuration.compactionAge = .seconds(60)
      configuration.compactionInterval = .seconds(60)
    }
    let storages = [Self.storage, Self.otherStorage].map { ($0, InMemoryStorageProvider(classPolicy: .unrestricted, serverClock: { time.now })) }
    self.time = time
    devices = try (0..<count).map { number in
      let routes = storages.map { settings, storage in
        let timed = ServerTimeStorageProvider(wrapping: storage, serverClock: { time.now })
        let lagging = LaggingListingStorageProvider(wrapping: timed, seed: seed &+ UInt64(number), probability: lag)
        return StorageRoute(settings: settings, lagging: lagging, faults: FaultInjectingStorageProvider(wrapping: lagging, seed: seed &* 7 &+ UInt64(number), plan: plan))
      }
      return try FolioDevice(
        "device-\(number)", in: directory.appending(path: "\(number)", directoryHint: .isDirectory), routes: routes, configuration: configuration, keychain: keychain, time: time,
        skew: number < skews.count ? skews[number] : 0, seed: seed &* 31 &+ UInt64(number))
    }
  }

  subscript(_ number: Int) -> FolioDevice { devices[number] }

  func advance(days: Double) { time.advance(by: days * 86_400) }

  /// Connects every device to the storage, the first of them making the vault.
  func connect() async throws {
    for device in devices {
      try await device.connect(to: Self.storage)
      keychain.deliver()
    }
  }

  /// Lets every device take in what the others did, until none has anything more to say. A storage that failed or was behind works from here on.
  func settle(_ taking: [FolioDevice]? = nil) async throws {
    let devices = taking ?? devices
    for device in devices { device.heal() }
    keychain.deliver()
    for _ in 0..<12 {
      let before = try await devices.asyncMap { try await ($0.unsent(), $0.written()) }
      for device in devices {
        time.advance(by: 1)
        try await device.sync()
        time.advance(by: 1)
        await device.runtime.foreground()
      }
      let after = try await devices.asyncMap { try await $0.written() }
      // With nothing sent in a whole round, everybody had seen everything when it began.
      if before.allSatisfy({ $0.0 == 0 }), before.map(\.1) == after { break }
    }
    for device in devices {
      #expect(device.runtime.status == .upToDate, "\(device.name)")
      #expect(try await device.unsent() == 0, "\(device.name) has something left to send")
    }
  }

  func end() async {
    for device in devices { await device.end() }
    try? FileManager.default.removeItem(at: directory)
  }

  private static func settings(_ name: String) -> SyncProviderSettings {
    .localFolder(SyncLocalFolderSettings(url: URL(filePath: "/storage/\(name)", directoryHint: .isDirectory)))
  }
}

/// How one device reaches a storage: through its own failures and its own late listings.
struct StorageRoute: Sendable {
  let settings: SyncProviderSettings
  let lagging: LaggingListingStorageProvider
  let faults: FaultInjectingStorageProvider
}

final class FolioDevice: Sendable {
  let name: String
  let workspace: FolioWorkspace
  let runtime: SyncRuntime
  /// As the app decides it: by the storage's clock once everything the storage holds is here.
  let expiry: @Sendable () async -> ExpiryClock?
  let keychain: InMemoryKeychain.Device
  private let routes: [StorageRoute]
  private let clock: @Sendable () -> Date

  init(
    _ name: String, in directory: URL, routes: [StorageRoute], configuration: SyncConfiguration, keychain: InMemoryKeychain, time: SharedTime, skew: TimeInterval, seed: UInt64
  ) throws {
    let vaults = directory.appending(path: "Vaults", directoryHint: .isDirectory)
    let vault = try #require(FolioVault(directory: vaults))
    let clock: @Sendable () -> Date = { time.now + skew }
    let trusted = TrustedClock(wallClock: clock, monotonic: time)
    let wallClock = SyncEngine.wallClock(preferring: trusted, device: clock)
    let store = try FolioStore.open(vault, wallClock: wallClock)
    let ids = SharedIDs(seed: seed)
    let workspace = FolioWorkspace(store, clock: clock, zone: { .gmt }, makeID: { ids.next() })
    let device = keychain.device(name)
    let service = "test.folio.sync"
    let environment = SyncStartupEnvironment(
      locationStore: try SyncLocationStore(url: directory.appending(path: "Sync/location.json"), outside: [vaults]),
      stores: SyncSecureStores(
        ring: device.store(service: service, scope: .synced), credentials: device.store(service: "\(service).credentials", scope: .synced),
        marker: device.store(service: "\(service).device", scope: .device), tokens: device.store(service: "\(service).tokens", scope: .device)),
      provider: { settings throws(StorageError) in
        guard let route = routes.first(where: { $0.settings == settings }) else { throw .unavailable("no such storage") }
        return route.faults
      }, hasUnlockedSinceBoot: { true }, awaitVaultConfirmation: {})
    let runtime = SyncRuntime(
      environment: environment, store: store, device: ReplicaDevice(name: name, platform: "Test", appVersion: "1"), trustedClock: trusted,
      configuration: configuration, clock: StandingClock(time: time), wallClock: wallClock)
    self.name = name
    self.workspace = workspace
    self.runtime = runtime
    self.keychain = device
    self.routes = routes
    self.clock = clock
    expiry = {
      guard await runtime.catchUp() else { return nil }
      if case .estimate = trusted.now() { return .trusted }
      return .device
    }
  }

  var upkeep: WorkspaceUpkeep { WorkspaceUpkeep(workspace, language: .english, expiry: expiry) }
  var pages: PageWrites { PageWrites(workspace) }
  var tags: TagWrites { TagWrites(workspace) }
  var databases: DatabaseWrites { DatabaseWrites(workspace) }
  var templates: TemplateWrites { TemplateWrites(workspace) }
  var versions: VersionWrites {
    let runtime = runtime
    return VersionWrites(workspace) { blob in try await runtime.fetchBlob(blob) }
  }
  var now: Date { clock() }

  func connect(to settings: SyncProviderSettings) async throws {
    await runtime.start()
    let choice: VaultChoice = if case .found(let id) = try await runtime.discover(settings) { .join(id) } else { .create }
    #expect(try await runtime.attach(settings, choice: choice).canSync, "\(name) has no key")
    await runtime.foreground()
  }

  /// One pass: takes in what the storage holds and sends what is new here. What it lost is kept at once, as the app does by following the store.
  func sync() async throws {
    await runtime.foreground()
    try await keep()
  }

  @discardableResult
  func keep() async throws -> Int { try await ConflictKeeper(workspace).keep() }

  /// How many changes this device has not sent.
  func unsent() async throws -> Int { try await workspace.store.pendingChanges(limit: .max).count }
  func written() async throws -> Int64 { try await workspace.store.read { try $0.lastSequence() } }

  func setFaults(_ enabled: Bool) {
    for route in routes {
      route.faults.setFaultsEnabled(enabled)
      route.lagging.setEnabled(enabled)
    }
  }

  func heal() {
    setFaults(false)
    for route in routes {
      route.faults.heal()
      route.lagging.heal()
    }
  }

  func end() async {
    await runtime.shutdown()
    try? workspace.store.close()
  }
}

/// What an owner does on a screen, for tests that say it one step at a time.
extension FolioDevice {
  func write(_ title: String, _ lines: [String] = [], in container: PageContainer = .workspace) async throws -> PageID {
    try await pages.createPage(PageDraft(title: title, blocks: lines.map { BlockBranch(Block(.paragraph, RichText($0))) }), in: container).page
  }

  func edit(_ page: PageID, _ change: (inout EditorState) -> Void) async throws {
    let saver = EditorSaver(workspace)
    var editor = try await saver.open(page)
    change(&editor)
    if let commit = editor.beginCommit() { _ = try await saver.save(commit) }
  }

  func setText(_ text: String, ofLine line: Int, on page: PageID) async throws {
    try await edit(page) { editor in
      let place = TextPlace.text(editor.tree.ordered[line])
      editor.insertText(text, replacing: 0..<(editor.tree.text(at: place)?.length ?? 0), in: place, at: now)
    }
  }

  func addLine(_ text: String, to page: PageID) async throws {
    try await edit(page) { $0.insert([BlockBranch(Block(.paragraph, RichText(text)))], at: BlockPosition(index: $0.tree.roots.count)) }
  }

  /// As dragging a block from one page to another does.
  func moveLine(_ line: Int, from page: PageID, to other: PageID) async throws {
    let branch = try await workspace.read { reads in
      let tree = try reads.blocks(of: page)
      return tree.branch(of: tree.ordered[line])
    }
    guard let branch else { return }
    try await edit(other) { _ = $0.paste([branch]) }
    try await edit(page) { _ = $0.delete([branch.block.id]) }
  }

  /// The first write of deleting a long page, after which the app is closed.
  func deletePart(of page: PageID) async throws {
    try await pages.trash([page])
    let purge = try await workspace.read { try PagePurge(page, in: $0) }
    #expect(try await workspace.write { _, transaction in try purge.step([page], in: &transaction) }?.isDone == false)
  }

  func deletePart(of page: PageID, _ blocks: some Sequence<BlockID>) async throws {
    try await pages.trash([page])
    let refs = blocks.map(\.ref)
    try await workspace.write { _, transaction in for ref in refs { try BlockRecord.purge(ref, in: &transaction) } }
  }

  func deleteForever(_ page: PageID) async throws {
    try await pages.trash([page])
    try await pages.deleteForever([page])
  }

  /// Every page the sidebar leads to as an indented title, each followed by its lines.
  func outline() async throws -> [String] {
    try await workspace.read { reads in
      let tree = try SidebarTree.load(in: reads)
      return try tree.lines(open: Set(try reads.all(PageRecord.self).map(\.id))).flatMap { line in
        let blocks = try reads.blocks(of: line.id)
        let indent = String(repeating: "  ", count: line.depth)
        return [indent + line.page.title] + blocks.ordered.map { "\(indent)- \(blocks[$0]?.text.plain ?? "")" }
      }
    }
  }

  func trash() async throws -> [String] { try await workspace.read { try TrashList.load(in: $0).items.map(\.page.title) } }

  func conflicts() async throws -> [String] { try await workspace.read { try ConflictList.load(in: $0).items.map(\.kept.plain) } }
}

extension SharedTime: MonotonicTimeSource {
  func nanoseconds() -> UInt64 { UInt64(max(now.timeIntervalSince1970, 0) * 1000) * 1_000_000 }
}

/// Follows the world's time and never wakes anyone, so that only what a test asks for runs.
struct StandingClock: Clock {
  struct Instant: InstantProtocol {
    let offset: Duration

    func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
    func duration(to other: Instant) -> Duration { other.offset - offset }
    static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
  }

  let time: SharedTime

  var now: Instant { Instant(offset: .milliseconds(Int64(time.now.timeIntervalSince(TestDesk.start) * 1000))) }
  var minimumResolution: Duration { .zero }

  func sleep(until deadline: Instant, tolerance: Duration?) async throws {
    while deadline > now { try await Task.sleep(for: .seconds(3600)) }
  }
}

extension Sequence where Element: Sendable {
  func asyncMap<Value>(_ transform: (Element) async throws -> Value) async rethrows -> [Value] {
    var values = [Value]()
    for element in self { values.append(try await transform(element)) }
    return values
  }
}
