import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import ShadowSyncRuntime

@Suite("SyncRuntime vault change", TestTimeLimit.standard)
struct SyncRuntimeVaultChangeTests {
  /// A phone and a tablet with one keychain, and two storages either of them can attach to.
  private struct World {
    static let elsewhere = RuntimeFixture.localFolder("elsewhere")

    let keychain = InMemoryKeychain()
    let first = ControlledProvider()
    let second = ControlledProvider()
    let phone: RuntimeHarness
    let tablet: RuntimeHarness

    init() throws {
      let (first, second) = (first, second)
      let route: @Sendable (SyncProviderSettings) -> any StorageProvider = { $0 == RuntimeFixture.iCloud ? first : second }
      phone = try RuntimeHarness(keychain.device("phone"), makeProvider: route)
      tablet = try RuntimeHarness(keychain.device("tablet"), makeProvider: route, automatic: nil)
    }

    /// The phone has written two notes and sent them to the first storage, then disconnected.
    static func disconnected() async throws -> World {
      let world = try World()
      await world.phone.runtime.start()
      await world.phone.runtime.foreground()
      try await world.phone.write("n1")
      try await world.phone.write("n2")
      await world.phone.advance(by: .seconds(60))
      #expect(try await !world.phone.hasPendingChanges())
      try await world.phone.runtime.detach()
      return world
    }

    func join(_ harness: RuntimeHarness, _ settings: SyncProviderSettings, _ storage: ControlledProvider) async throws {
      await harness.runtime.start()
      keychain.deliver()
      let vault = try #require(try await RuntimeFixture.hint(in: storage))
      #expect(try await harness.runtime.attach(settings, choice: .join(vault)) == .vault(.ready(vault: vault)))
      await harness.advance(by: .seconds(60))
    }

    func shutdown() async {
      await phone.runtime.shutdown()
      await tablet.runtime.shutdown()
    }
  }

  @Test func shouldBringEverythingToAStorageConnectedAfterADisconnect() async throws {
    let world = try await World.disconnected()
    try await world.phone.write("n3")

    guard case .vault(.ready) = try await world.phone.runtime.attach(World.elsewhere, choice: .create) else { throw RuntimeFixtureFailure("the phone did not connect") }
    await world.phone.advance(by: .seconds(60))
    try await world.join(world.tablet, World.elsewhere, world.second)

    #expect(try await world.tablet.titles() == ["n1": "n1", "n2": "n2", "n3": "n3"])
    #expect(world.phone.runtime.status == .upToDate)
    #expect(world.tablet.runtime.status == .upToDate)
    await world.shutdown()
  }

  @Test func shouldSendNothingAgainWhenTheSameStorageIsConnectedAgain() async throws {
    let world = try await World.disconnected()
    let puts = world.first.replicaPuts
    let replica = world.phone.store.replica

    try await world.join(world.phone, RuntimeFixture.iCloud, world.first)

    #expect(world.first.replicaPuts == puts)
    #expect(world.phone.store.replica == replica)
    #expect(world.phone.runtime.status == .upToDate)
    await world.shutdown()
  }

  @Test func shouldBringARouteAlongUnderItsOwnVaultAndPrefix() async throws {
    let world = try World()
    let (first, second) = (world.first, world.second)
    let device = world.keychain.device("phone")
    let directory = try TemporaryDirectory()
    let route = try #require(SyncStoreRoute("activity"))
    let startup = { (route: SyncStoreRoute?) throws -> SyncStartup in
      SyncStartup(
        SyncStartupEnvironment(
          locationStore: try directory.locationStore(), stores: RuntimeFixture.stores(device), automatic: RuntimeFixture.iCloud,
          provider: { $0 == RuntimeFixture.iCloud ? first : second }, account: { .available(SyncAccountBinding(kind: $0.kind, account: "user-one")) },
          hasUnlockedSinceBoot: { true }, awaitVaultConfirmation: {}, route: route))
    }
    let (primary, routed) = (try startup(nil), try startup(route))
    let store = try RuntimeFixture.openStore()
    let ref = EntityRef(kind: RuntimeFixture.note, key: try #require(EntityKey("n1")))
    let send = { () async throws -> ReplicaBootstrap in
      let attachment = try #require(try await routed.evaluate().attachment)
      let engine = attachment.engine(store: store, device: RuntimeFixture.phone, trustedClock: TrustedClock())
      let result = try await engine.start()
      _ = try await engine.upload()
      return result
    }
    _ = try await primary.evaluate()
    _ = try await store.write { transaction in try transaction.set(ref, ["title": .string("Routed")]) }
    _ = try await send()
    let left = (try await first.listAll(prefix: ""), store.replica)

    try await primary.detach()
    #expect(try await routed.evaluate().phase == .detached)
    #expect(try await store.read { try $0.state(of: ref) } != nil)
    _ = try await primary.attach(World.elsewhere, choice: .create)
    #expect(try await send() == .reminted(from: left.1, reason: .vaultChanged))
    #expect(try await send() == .alreadyRunning)

    #expect(try await first.listAll(prefix: "") == left.0)
    #expect(try await second.listAll(prefix: VaultPath.replicasPrefix).isEmpty)
    let reader = try RuntimeFixture.openStore()
    let engine = try #require(try await routed.evaluate().attachment).engine(store: reader, device: RuntimeFixture.tablet, trustedClock: TrustedClock())
    _ = try await engine.start()
    _ = try await engine.download()
    #expect(try await reader.read { try $0.state(of: ref) } != nil)
    await world.shutdown()
  }
}
