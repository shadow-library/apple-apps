import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncCloudKit
import ShadowTestSupport
import Synchronization
import Testing

@testable import ShadowSyncRuntime

/// One iCloud account's zones and the folders of a drive, shared by every device.
private final class SharedStorages: Sendable {
  private struct State {
    var zones: [SyncICloudSettings: FakeCloudKitZone] = [:]
    var folders: [SyncProviderSettings: ControlledProvider] = [:]
  }

  private let state = Mutex(State())

  func zone(_ settings: SyncICloudSettings) -> FakeCloudKitZone {
    state.withLock { state in
      if let made = state.zones[settings] { return made }
      let made = FakeCloudKitZone(configuration: try? settings.configuration(), epoch: RuntimeFixture.start)
      state.zones[settings] = made
      return made
    }
  }

  func folder(_ settings: SyncProviderSettings) -> ControlledProvider {
    state.withLock { state in
      if let made = state.folders[settings] { return made }
      let made = ControlledProvider()
      state.folders[settings] = made
      return made
    }
  }
}

/// How one device reaches the storages: it keeps an index of its own for each zone, as an app does in its files.
private final class DeviceReach: Sendable {
  private let storages: SharedStorages
  private let zones = Mutex<[SyncICloudSettings: CloudKitStorageProvider]>([:])

  init(_ storages: SharedStorages) {
    self.storages = storages
  }

  func provider(_ settings: SyncProviderSettings) -> any StorageProvider {
    guard case .iCloud(let iCloud) = settings else { return storages.folder(settings) }
    return zones.withLock { zones in
      if let made = zones[iCloud] { return made }
      let made = CloudKitStorageProvider(client: storages.zone(iCloud), stateStore: InMemoryCloudKitStateStore())
      zones[iCloud] = made
      return made
    }
  }
}

/// A phone and a tablet with one keychain that sync one vault, first at the place named.
private struct MoveBackWorld {
  static let zones: [SyncProviderSettings] = {
    guard let first = try? CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.test") else { preconditionFailure("fixture container is valid") }
    return first.vaultZones.map { .iCloud(SyncICloudSettings($0)) }
  }()
  static let folders = ["Sync", "Sync 2", "Sync 3", "Sync 4", "Sync 5"].map(RuntimeFixture.localFolder)

  let keychain = InMemoryKeychain()
  let storages = SharedStorages()
  let phone: RuntimeHarness
  let tablet: RuntimeHarness

  init(at first: SyncProviderSettings) throws {
    let (phoneReach, tabletReach) = (DeviceReach(storages), DeviceReach(storages))
    phone = try RuntimeHarness(keychain.device("phone"), makeProvider: { phoneReach.provider($0) }, automatic: first)
    tablet = try RuntimeHarness(keychain.device("tablet"), makeProvider: { tabletReach.provider($0) }, automatic: first)
  }

  static func synced(at first: SyncProviderSettings) async throws -> MoveBackWorld {
    let world = try MoveBackWorld(at: first)
    await world.phone.runtime.start()
    await world.phone.runtime.foreground()
    try await world.phone.write("phone-early")
    await world.phone.advance(by: .seconds(60))
    world.keychain.deliver()
    await world.tablet.runtime.start()
    await world.tablet.runtime.foreground()
    try await world.tablet.write("tablet-early")
    await world.settle()
    #expect(try await world.phone.titles().keys.sorted() == ["phone-early", "tablet-early"])
    return world
  }

  /// A device new to the vault, which attaches nothing on its own.
  func newcomer() throws -> RuntimeHarness {
    let reach = DeviceReach(storages)
    let harness = try RuntimeHarness(keychain.device("newcomer"), makeProvider: { reach.provider($0) }, automatic: nil)
    keychain.deliver()
    return harness
  }

  func zone(_ settings: SyncProviderSettings) throws -> FakeCloudKitZone {
    guard case .iCloud(let iCloud) = settings else { throw RuntimeFixtureFailure("not a zone") }
    return storages.zone(iCloud)
  }

  func files(at settings: SyncProviderSettings) async throws -> [ObjectKey] {
    try await DeviceReach(storages).provider(settings).listAll(prefix: "").map(\.key)
  }

  /// As the owner does with the storage's own tools.
  func deleteFolder(_ settings: SyncProviderSettings) async throws {
    let folder = storages.folder(settings).inner
    try await folder.delete(try await folder.listAll(prefix: "").map(\.key))
  }

  func settle() async {
    for _ in 0..<3 {
      await tablet.advance(by: .seconds(60))
      await phone.advance(by: .seconds(60))
    }
    await tablet.advance(by: .seconds(60))
  }

  /// Moves the vault from where `device` syncs to the place its own look at the storage chose.
  @discardableResult
  func move(_ device: RuntimeHarness, into places: [SyncProviderSettings]) async throws -> SyncProviderSettings {
    let place = try #require(try await device.runtime.look(in: places, for: .moving))
    #expect(place.discovery == .empty)
    guard case .moved(_, let location) = try await device.runtime.moveVault(to: place.settings) else { throw RuntimeFixtureFailure("the move did not finish") }
    await device.advance(by: .seconds(60))
    #expect(device.runtime.status == .upToDate)
    return location.settings
  }

  /// Follows every notice the device meets, and returns where they led.
  func follow(_ device: RuntimeHarness) async throws -> [SyncProviderSettings] {
    var led: [SyncProviderSettings] = []
    for _ in 0..<5 {
      await device.advance(by: .seconds(60))
      guard case .vaultMoved(let notice) = await device.runtime.currentPhase else { return led }
      let target = try #require(notice.targetLocation?.settings)
      guard case .moved = try await device.runtime.followMove(to: target) else { throw RuntimeFixtureFailure("the device did not follow") }
      led.append(target)
    }
    throw RuntimeFixtureFailure("the notices never ended")
  }

  /// Joins the vault where a device's own look at the storage found it.
  @discardableResult
  func join(_ device: RuntimeHarness, among places: [SyncProviderSettings]) async throws -> SyncProviderSettings {
    let place = try #require(try await device.runtime.look(in: places, for: .joining))
    guard case .found(let vault) = place.discovery else { throw RuntimeFixtureFailure("no vault was found: \(place.discovery)") }
    guard case .vault(.ready) = try await device.runtime.attach(place.settings, choice: .join(vault)) else { throw RuntimeFixtureFailure("the vault was not joined") }
    return place.settings
  }

  func expectConverged(on titles: [String], _ comment: Comment? = nil) async throws {
    #expect(try await phone.titles().keys.sorted() == titles.sorted(), comment)
    #expect(try await tablet.titles().keys.sorted() == titles.sorted(), comment)
    #expect(phone.runtime.status == .upToDate, comment)
    #expect(tablet.runtime.status == .upToDate, comment)
  }

  /// Every note is in the storage itself, not only on the devices that wrote it.
  func expectNewcomerReads(_ titles: [String], among places: [SyncProviderSettings], at expected: SyncProviderSettings) async throws {
    let newcomer = try newcomer()
    await newcomer.runtime.start()
    await newcomer.runtime.foreground()
    #expect(try await join(newcomer, among: places) == expected)
    #expect(try await follow(newcomer).isEmpty)
    #expect(try await newcomer.titles().keys.sorted() == titles.sorted())
    await newcomer.runtime.shutdown()
  }

  func shutdown() async {
    await phone.runtime.shutdown()
    await tablet.runtime.shutdown()
  }
}

@Suite("Moving a vault back", TestTimeLimit.standard)
struct SyncMoveBackTests {
  private static let zones = MoveBackWorld.zones
  private static let folders = MoveBackWorld.folders

  @Test func shouldReturnToICloudInAZoneOfItsOwnAndLeadADeviceThatKnowsOnlyTheFirst() async throws {
    let world = try await MoveBackWorld.synced(at: Self.zones[0])
    let left = try await world.files(at: Self.zones[0])
    #expect(try await world.move(world.phone, into: Self.folders) == Self.folders[0])
    try await world.phone.write("phone-on-the-drive")
    await world.phone.advance(by: .seconds(60))
    try await world.tablet.write("tablet-unsent")

    await #expect {
      _ = try await world.phone.runtime.moveVault(to: Self.zones[0])
    } throws: { error in
      if case SyncMoveError.targetHoldsVault = error { true } else { false }
    }
    await world.phone.advance(by: .seconds(60))
    #expect(world.phone.runtime.status == .upToDate, "a refused move leaves sync where it was")
    #expect(try await world.move(world.phone, into: Self.zones) == Self.zones[1])
    try await world.phone.write("phone-back")
    await world.phone.advance(by: .seconds(60))

    #expect(try await world.follow(world.tablet) == [Self.folders[0], Self.zones[1]])
    await world.settle()
    let titles = ["phone-early", "tablet-early", "phone-on-the-drive", "tablet-unsent", "phone-back"]
    try await world.expectConverged(on: titles)
    #expect(Set(try await world.files(at: Self.zones[0])).isSuperset(of: left), "what was left behind stays where it was")
    try await world.expectNewcomerReads(titles, among: Self.zones, at: Self.zones[1])
    await world.shutdown()
  }

  @Test func shouldReturnToADriveInItsNextFolderAndInTheFirstOnceTheOwnerDeletedIt() async throws {
    let world = try await MoveBackWorld.synced(at: Self.folders[0])
    _ = try await world.phone.runtime.moveVault(to: Self.folders[1])
    #expect(try await world.follow(world.tablet) == [Self.folders[1]])
    await #expect {
      _ = try await world.phone.runtime.moveVault(to: Self.folders[0])
    } throws: { error in
      if case SyncMoveError.targetHoldsVault = error { true } else { false }
    }
    #expect(try await world.phone.runtime.look(in: Self.folders, for: .moving)?.settings == Self.folders[2])

    try await world.deleteFolder(Self.folders[0])
    try await world.expectNewcomerReads(["phone-early", "tablet-early"], among: Self.folders, at: Self.folders[1])
    #expect(try await world.move(world.phone, into: Self.folders) == Self.folders[0])
    try await world.phone.write("phone-back")
    #expect(try await world.follow(world.tablet) == [Self.folders[0]])
    await world.settle()

    try await world.expectConverged(on: ["phone-early", "tablet-early", "phone-back"])
    try await world.expectNewcomerReads(["phone-early", "tablet-early", "phone-back"], among: Self.folders, at: Self.folders[0])
    await world.shutdown()
  }

  @Test func shouldReturnToICloudAfterTheOwnerDeletedTheAppsDataThere() async throws {
    let world = try await MoveBackWorld.synced(at: Self.zones[0])
    try await world.move(world.phone, into: Self.folders)
    #expect(try await world.follow(world.tablet) == [Self.folders[0]])
    let zone = try world.zone(Self.zones[0])
    zone.deleteZone(.purged)

    #expect(try await world.phone.runtime.look(in: Self.zones, for: .moving) == VaultPlace(settings: Self.zones[0], discovery: .empty))
    #expect(!zone.zoneExists, "looking creates nothing")
    #expect(try await world.move(world.phone, into: Self.zones) == Self.zones[0])
    #expect(try await world.follow(world.tablet) == [Self.zones[0]])
    try await world.tablet.write("tablet-back")
    await world.settle()

    try await world.expectConverged(on: ["phone-early", "tablet-early", "tablet-back"])
    await world.shutdown()
  }

  /// The tablet sent a note to the first zone after the phone had copied everything, and wrote another it never sent.
  private func leftBehind() async throws -> (world: MoveBackWorld, titles: [String]) {
    let world = try await MoveBackWorld.synced(at: Self.zones[0])
    let drive = world.storages.folder(Self.folders[0])
    drive.holdNext(.replicaPut)
    let move = Task { try await world.phone.runtime.moveVault(to: Self.folders[0]) }
    await drive.waitUntilHeld()
    try await world.tablet.write("tablet-sent")
    await world.tablet.advance(by: .seconds(60))
    #expect(try await !world.tablet.hasPendingChanges())
    drive.releaseHeld()
    _ = try await move.value
    try await world.phone.write("phone-on-the-drive")
    await world.phone.advance(by: .seconds(60))
    await world.tablet.advance(by: .seconds(60))
    guard case .vaultMoved = await world.tablet.runtime.currentPhase else { throw RuntimeFixtureFailure("the tablet did not see the move") }
    try await world.tablet.write("tablet-unsent")
    return (world, ["phone-early", "tablet-early", "tablet-sent", "tablet-unsent", "phone-on-the-drive"])
  }

  @Test(arguments: [false, true])
  func shouldLoseNothingOfADeviceWhoseNoticeLeadsToACopyThatIsGone(purgesICloud: Bool) async throws {
    let (world, titles) = try await leftBehind()
    if purgesICloud { try world.zone(Self.zones[0]).deleteZone(.purged) }
    let back = try await world.move(world.phone, into: Self.zones)
    #expect(back == Self.zones[purgesICloud ? 0 : 1])
    try await world.deleteFolder(Self.folders[0])
    if !purgesICloud {
      await #expect {
        _ = try await world.tablet.runtime.followMove(to: Self.folders[0])
      } throws: { error in
        if case SyncMoveError.targetMissingVault = error { true } else { false }
      }
    }

    try await world.tablet.runtime.detach()
    #expect(try await world.join(world.tablet, among: Self.zones) == back)
    await world.settle()

    try await world.expectConverged(on: titles)
    try await world.expectNewcomerReads(titles, among: Self.zones, at: back)
    await world.shutdown()
  }

  /// As a device restored from its backup, whose marker is not in it.
  @Test func shouldSendAgainWhatTheDeviceSentAsAnEarlierReplica() async throws {
    let world = try await MoveBackWorld.synced(at: Self.zones[0])
    let drive = world.storages.folder(Self.folders[0])
    drive.holdNext(.replicaPut)
    let move = Task { try await world.phone.runtime.moveVault(to: Self.folders[0]) }
    await drive.waitUntilHeld()
    try await world.tablet.write("tablet-sent")
    await world.tablet.advance(by: .seconds(60))
    #expect(try await !world.tablet.hasPendingChanges())
    drive.releaseHeld()
    _ = try await move.value
    let vault = try #require(await world.tablet.runtime.attachedLocation?.location.vault)
    await world.tablet.runtime.shutdown()
    try DeviceMarker(store: RuntimeFixture.stores(world.tablet.keychain).marker).clear(vault: vault)
    let reach = DeviceReach(world.storages)
    let restored = try RuntimeHarness(
      world.tablet.keychain, makeProvider: { reach.provider($0) }, directory: world.tablet.directory, store: world.tablet.store, automatic: Self.zones[0])
    let earlier = restored.store.replica
    await restored.runtime.start()
    await restored.runtime.foreground()
    #expect(restored.store.replica != earlier)
    guard case .vaultMoved = await restored.runtime.currentPhase else { throw RuntimeFixtureFailure("the tablet did not see the move") }
    let back = try await world.move(world.phone, into: Self.zones)
    try await world.deleteFolder(Self.folders[0])

    try await restored.runtime.detach()
    #expect(try await world.join(restored, among: Self.zones) == back)
    await restored.advance(by: .seconds(60))
    await world.phone.advance(by: .seconds(60))

    #expect(try await world.phone.titles().keys.sorted() == ["phone-early", "tablet-early", "tablet-sent"])
    #expect(try await restored.titles().keys.sorted() == ["phone-early", "tablet-early", "tablet-sent"])
    await restored.runtime.shutdown()
    await world.shutdown()
  }

  @Test func shouldBringEverythingToAnOlderCopyTheOwnerConnectsAgainByHand() async throws {
    let world = try await MoveBackWorld.synced(at: Self.zones[0])
    try await world.move(world.phone, into: Self.folders)
    #expect(try await world.follow(world.tablet) == [Self.folders[0]])
    try await world.tablet.write("tablet-on-the-drive")
    await world.settle()
    let titles = ["phone-early", "tablet-early", "tablet-on-the-drive"]
    try await world.expectConverged(on: titles)

    for device in [world.phone, world.tablet] {
      try await device.runtime.detach()
      #expect(try await world.join(device, among: Self.zones) == Self.zones[0])
      await device.advance(by: .seconds(60))
      #expect(device.runtime.status == .upToDate, "the notice there is from a replica the device knows as retired")
    }
    try await world.phone.write("phone-late")
    await world.settle()

    try await world.expectConverged(on: titles + ["phone-late"])
    await world.shutdown()
  }

  @Test func shouldNeverMoveInBesideAnotherVault() async throws {
    let world = try await MoveBackWorld.synced(at: Self.zones[0])
    try await world.move(world.phone, into: Self.folders)
    let stranger = InMemoryKeychain().device("stranger")
    let other = try await VaultSetup(provider: DeviceReach(world.storages).provider(Self.zones[1]), ringStore: RuntimeFixture.stores(stranger).ring).create().vault

    #expect(try await world.phone.runtime.look(in: Self.zones, for: .moving) == VaultPlace(settings: Self.zones[1], discovery: .found(other)))
    await #expect(throws: SyncMoveError.self) { _ = try await world.phone.runtime.moveVault(to: Self.zones[1]) }
    try world.zone(Self.zones[0]).deleteZone(.purged)
    #expect(
      try await world.phone.runtime.look(in: Self.zones, for: .moving) == VaultPlace(settings: Self.zones[1], discovery: .found(other)),
      "an empty place before another vault is not one of its own")
    await world.shutdown()
  }

  @Test func shouldJoinTheVaultWhereItIsInUseRatherThanTheCopyOfAMoveGivenUp() async throws {
    let world = try await MoveBackWorld.synced(at: Self.folders[0])
    let (source, copy) = (world.storages.folder(Self.folders[0]), world.storages.folder(Self.folders[1]))
    copy.holdNext(.replicaPut)
    let move = Task { try await world.phone.runtime.moveVault(to: Self.folders[1]) }
    await copy.waitUntilHeld()
    source.failPuts(with: .unavailable("no notice can be put"))
    copy.releaseHeld()
    await #expect(throws: SyncMoveError.self) { _ = try await move.value }
    source.failPuts(with: nil)
    try await world.phone.runtime.abandonMove()
    #expect(try await world.files(at: Self.folders[1]).contains(VaultPath.hint))
    try await world.phone.write("phone-late")
    await world.settle()

    try await world.expectNewcomerReads(["phone-early", "tablet-early", "phone-late"], among: Self.folders, at: Self.folders[0])
    await world.shutdown()
  }

  @Test func shouldOfferTheFirstPlaceOfAStorageThatHoldsNoVault() async throws {
    let world = try MoveBackWorld(at: Self.zones[0])

    #expect(try await world.phone.runtime.look(in: Self.zones, for: .joining) == VaultPlace(settings: Self.zones[0], discovery: .empty))
    #expect(try await world.phone.runtime.look(in: [], for: .joining) == nil)
    #expect(try Self.zones.prefix(4).allSatisfy { try !world.zone($0).zoneExists })
    await world.shutdown()
  }
}
