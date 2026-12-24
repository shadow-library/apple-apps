import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import ShadowSync

private let first = VaultChangeWorld.first
private let second = VaultChangeWorld.second
private let third = VaultChangeWorld.third
private let beforeCrossing: [ReplicaLifecycleStep] = [.remintTokenRecorded, .remintTokenClaimed, .remintPrepared]
private let afterCrossing: [ReplicaLifecycleStep] = [.remintMoved, .remintDeclared, .remintMarked]

private func isInjected(_ error: SyncError?) -> Bool {
  switch error {
  case .lifecycle(.corruptState("injected crash"))?, .corruptState("injected crash")?: true
  default: false
  }
}

/// The phone and the tablet have each written in the first vault, and both have everything there.
private func syncedInFirst(_ world: VaultChangeWorld) async throws -> (phone: VaultStore, tablet: VaultStore) {
  let phone = try await world.started(try world.open("phone"), as: "phone", to: first)
  try await phone.writeNotes(3)
  _ = try await phone.uploaded()
  let tablet = try await world.joined("tablet", to: first)
  try await tablet.store.setNote("tablet", "written on the tablet")
  _ = try await tablet.uploaded()
  _ = try await phone.engine.sync()
  #expect(try await phone.pendingLines().isEmpty)
  #expect(try await phone.store.noteTitles().count == 4)
  return (phone.store, tablet.store)
}

private func expectSentOnce(to vault: VaultID, from store: VaultStore, in world: VaultChangeWorld) async throws {
  let sent = try await world.sent(to: vault).filter { !SyncKernelSchema.kinds.contains($0.entity) }.map(SentChange.init)
  #expect(sent.count == Set(sent).count, "a change was sent twice")
  let held = try await store.loadState(.vault).records(schema: 3).filter { !SyncKernelSchema.kinds.contains($0.entity) }.map(SentChange.init)
  #expect(Set(held).isSubset(of: sent))
}

/// The directory names `replicas` alone, each but the last retired in favour of the last or of one that leads to it.
private func expectChain(_ replicas: [ReplicaID], in harness: SyncHarness) async throws {
  let directory = try await harness.directory()
  let current = try #require(replicas.last)
  #expect(Set(directory.replicas.map(\.replica)) == Set(replicas))
  #expect(directory.lineage(of: [current]) == Set(replicas))
  #expect(directory.replicas.filter { $0.state == .active }.map(\.replica) == [current])
}

@Suite("Vault change", TestTimeLimit.standard)
struct SyncVaultChangeTests {
  @Test("should send everything it holds to a new vault, so a second device joining there gets it all")
  func shouldSendEverythingToANewVault() async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    try await store.setNote("detached", "written while disconnected")
    let (content, left) = (try await store.content(), store.replica)

    let phone = try world.attached(store, as: "phone", to: second)
    #expect(try await phone.engine.start() == .reminted(from: left, reason: .vaultChanged))
    _ = try await phone.engine.sync()

    let laptop = try await world.joined("laptop", to: second)
    #expect(try await laptop.content() == content)
    #expect(try await phone.content() == content)
    try await expectSentOnce(to: second, from: store, in: world)
  }

  @Test("should send nothing again when it is attached to the new vault again")
  func shouldSendOnce() async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    let phone = try await world.started(store, as: "phone", to: second)
    _ = try await phone.uploaded()
    let replica = store.replica

    let again = try world.attached(store, as: "phone", to: second)
    #expect(try await again.engine.start() == .alreadyRunning)

    #expect(try await again.engine.upload() == .nothingToUpload)
    #expect(store.replica == replica)
  }

  @Test("should send only unsent changes when it is attached to the same vault again, with or without its device marker", arguments: [true, false])
  func shouldNotResendToTheSameVault(_ keepsMarker: Bool) async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    let sent = Set(try await world.sent(to: first).map(SentChange.init))
    let replica = store.replica
    try await store.setNote("detached", "written while disconnected")

    let phone = try world.attached(store, as: keepsMarker ? "phone" : "phone-restored", to: first)
    #expect(try await phone.engine.start() == (keepsMarker ? .alreadyRunning : .reminted(from: replica, reason: .markerMissing)))
    _ = try await phone.engine.sync()

    let added = try await world.sent(to: first).filter { !sent.contains(SentChange($0)) && $0.entity == SyncFixture.note }
    #expect(added.map(\.key.rawValue) == ["detached"])
    try await expectSentOnce(to: first, from: store, in: world)
  }

  @Test("should merge both ways when it joins a vault that already has other content, the later write of a shared key winning")
  func shouldMergeWhenJoining() async throws {
    let world = VaultChangeWorld()
    let laptop = try await world.started(try world.open("laptop"), as: "laptop", to: second)
    try await laptop.store.setNote("n0", "written first")
    try await laptop.store.setNote("laptop", "written on the laptop")
    _ = try await laptop.uploaded()
    let store = try await syncedInFirst(world).phone

    let phone = try await world.started(store, as: "phone", to: second)
    _ = try await phone.engine.sync()
    _ = try await laptop.engine.sync()

    #expect(try await phone.content() == laptop.content())
    let titles = try await phone.store.noteTitles()
    #expect(titles["laptop"] == "written on the laptop" && titles.count == 5)
    #expect(titles["n0"] == (try await laptop.store.noteTitles()["n0"]))
    let mine = try #require(try await clock(of: "n0", sentTo: first, in: world))
    let theirs = try #require(try await clock(of: "n0", sentTo: second, by: laptop.store.replica, in: world))
    #expect(titles["n0"] == (mine > theirs ? "Title 0" : "written first"))
  }

  @Test("should keep the clock of every change it sends and stamp later ones above them all")
  func shouldKeepClocks() async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    let before = Set(try await store.loadState(.vault).records(schema: 3).filter { $0.entity == SyncFixture.note }.map(SentChange.init))

    let phone = try await world.started(store, as: "phone", to: second)
    try await store.setNote("later", "written in the new vault")
    _ = try await phone.uploaded()

    let sent = try await world.sent(to: second).filter { $0.entity == SyncFixture.note }.map(SentChange.init)
    #expect(Set(sent.prefix(before.count)) == before)
    #expect(sent.map(\.clock) == sent.map(\.clock).sorted())
  }

  @Test("should finish a change of vault interrupted after any step, sending each change once", arguments: beforeCrossing + afterCrossing)
  func shouldFinishAfterACrash(_ step: ReplicaLifecycleStep) async throws {
    let world = VaultChangeWorld()
    let left = try await syncedInFirst(world).phone.replica
    let content = try await world.open("phone").content()
    let crashed = try world.attached(try world.open("phone"), as: "phone", to: second, lifecycleCrashAt: step)
    #expect(isInjected(await #expect(throws: SyncError.self) { try await crashed.engine.start() }))

    let store = try world.open("phone")
    let phone = try world.attached(store, as: "phone", to: second)
    #expect(try await phone.engine.start() == .reminted(from: left, reason: .vaultChanged))
    _ = try await phone.engine.sync()

    #expect(try await world.joined("laptop", to: second).content() == content)
    try await expectChain([left, store.replica], in: phone)
    try await expectSentOnce(to: second, from: store, in: world)
  }

  @Test("should finish the first upload to the new vault interrupted after any step, sending each change once", arguments: SyncUploadStep.allCases)
  func shouldFinishTheUploadAfterACrash(_ step: SyncUploadStep) async throws {
    let world = VaultChangeWorld()
    let content = try await syncedInFirst(world).phone.content()
    let configuration = SyncConfiguration(maximumSegmentLines: 2)
    let crashed = try world.attached(try world.open("phone"), as: "phone", to: second, configuration: configuration, crashAt: step)
    _ = try await crashed.engine.start()
    #expect(isInjected(await #expect(throws: SyncError.self) { try await crashed.engine.upload() }))

    let store = try world.open("phone")
    let phone = try world.attached(store, as: "phone", to: second, configuration: configuration)
    #expect(try await phone.engine.start() == .alreadyRunning)
    _ = try await phone.engine.sync()

    #expect(try await world.joined("laptop", to: second).content() == content)
    try await expectSentOnce(to: second, from: store, in: world)
  }

  @Test("should go on as the same replica when the change is given up before it crossed over", arguments: beforeCrossing)
  func shouldReturnBeforeCrossing(_ step: ReplicaLifecycleStep) async throws {
    let world = VaultChangeWorld()
    let replica = try await syncedInFirst(world).phone.replica
    let sent = try await world.sent(to: first).count
    let crashed = try world.attached(try world.open("phone"), as: "phone", to: second, lifecycleCrashAt: step)
    #expect(isInjected(await #expect(throws: SyncError.self) { try await crashed.engine.start() }))

    let store = try world.open("phone")
    let phone = try world.attached(store, as: "phone", to: first)
    #expect(try await phone.engine.start() == .alreadyRunning)

    #expect(try await phone.engine.upload() == .nothingToUpload)
    #expect(store.replica == replica)
    #expect(try await world.sent(to: first).count == sent)
    #expect(try await world.storage(second).listAll(prefix: "").isEmpty)
  }

  @Test("should go to a third vault, or back, when the change is given up after it crossed over", arguments: afterCrossing, [first, third])
  func shouldLeaveAfterCrossing(_ step: ReplicaLifecycleStep, _ next: VaultID) async throws {
    let world = VaultChangeWorld()
    let synced = try await syncedInFirst(world).phone
    let (left, content) = (synced.replica, try await synced.content())
    let crashed = try world.attached(try world.open("phone"), as: "phone", to: second, lifecycleCrashAt: step)
    #expect(isInjected(await #expect(throws: SyncError.self) { try await crashed.engine.start() }))

    let store = try world.open("phone")
    let between = store.replica
    let phone = try await world.started(store, as: "phone", to: next)
    try await expectChain([left, between, store.replica], in: phone)
    _ = try await phone.engine.sync()

    #expect(try await world.joined("laptop", to: next).content() == content)
    #expect(try await phone.directory().entry(for: store.replica)?.state == .active)
    #expect(try await world.storage(second).listAll(prefix: "").isEmpty)
  }

  @Test("should give a copy its own id when the database is copied while it changes vaults", arguments: beforeCrossing + afterCrossing)
  func shouldSplitACopyMadeMidway(_ step: ReplicaLifecycleStep) async throws {
    let world = VaultChangeWorld()
    let content = try await syncedInFirst(world).phone.content()
    let crashed = try world.attached(try world.open("phone"), as: "phone", to: second, lifecycleCrashAt: step)
    #expect(isInjected(await #expect(throws: SyncError.self) { try await crashed.engine.start() }))
    try ReplicaFixture.copyDatabase(from: world.directory.database("phone"), to: world.directory.database("copy"))

    let phone = try await world.started(try world.open("phone"), as: "phone", to: second)
    let copy = try await world.started(try world.open("copy"), as: "copy", to: second)
    #expect(phone.store.replica != copy.store.replica)
    for _ in 0..<3 {
      _ = try await phone.engine.sync()
      _ = try await copy.engine.sync()
    }

    for harness in [phone, copy] { #expect(try await harness.content() == content) }
    let active = try await phone.directory().replicas.filter { $0.state == .active }.map(\.replica)
    #expect(Set(active) == [phone.store.replica, copy.store.replica])
  }

  private func clock(of key: String, sentTo vault: VaultID, by replica: ReplicaID? = nil, in world: VaultChangeWorld) async throws -> HLCTimestamp? {
    try await world.sent(to: vault).first { $0.entity == SyncFixture.note && $0.key.rawValue == key && (replica == nil || $0.clock.replica == replica) }?.clock
  }
}

extension SyncVaultChangeTests {
  @Test("should leave the last vault's other replicas, keys, recovery phrases and adoptions behind and take its schema floor along")
  func shouldLeaveTheLastVaultsRecords() async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    let earlier = store.replica
    let left = try await world.started(store, as: "phone", to: first)
    let recipient = RecoveryKey(secret: .generate(), vault: first).recipient
    let gone = ReplicaID(UUID.v7())
    let unheld = try #require(KeyID("ffffffff-ffff-7fff-bfff-ffffffffffff"))
    try await left.raiseDirectoryFloors(key: unheld, schema: 2)
    try await store.write { transaction in
      try ReplicaDirectory.setRecovery(recipient, createdMillis: 1, in: &transaction)
      try ReplicaDirectory.recordAdoption(SyncAdoptionFact(adopted: gone, adopter: store.replica, through: 3, at: 4, baseUpTo: 0), in: &transaction)
    }
    #expect(try await left.engine.upload() == .awaitingKey(floor: unheld))

    let phone = try await world.started(store, as: "phone", to: second)
    _ = try await phone.uploaded()

    let directory = try await phone.directory()
    try await expectChain([earlier, store.replica], in: phone)
    #expect(directory.keyFloor == nil && directory.recoveries.isEmpty && directory.adoptions.isEmpty)
    #expect(directory.minimumSchema == 2)
    #expect(try await phone.savedFloors() == SyncFloors(key: nil, schema: 2))
    #expect(try await world.joined("laptop", to: second).directory().replicas.contains { $0.replica == store.replica })
    #expect(Set(try await world.sent(to: second).map(\.entity)) == [SyncFixture.note, SyncKernelSchema.replicaKind, SyncKernelSchema.schemaFloorKind])
    #expect(try await phone.appliedFiles().isEmpty)
    let dependencies = try await phone.segments(of: store.replica).flatMap(\.file.header.dependencies.keys)
    #expect(dependencies.isEmpty)
  }

  @Test("should sync again with the vault it left once, both ways, and retire the replica it left there")
  func shouldReturnToTheFirstVault() async throws {
    let world = VaultChangeWorld()
    let (store, tabletStore) = try await syncedInFirst(world)
    let left = store.replica
    let there = try await world.started(store, as: "phone", to: second)
    try await store.setNote("second", "written in the second vault")
    _ = try await there.uploaded()
    let between = store.replica
    let tablet = try await world.started(tabletStore, as: "tablet", to: first)
    try await tabletStore.setNote("meanwhile", "written in the first vault")
    _ = try await tablet.uploaded()

    let phone = try await world.started(store, as: "phone", to: first)
    for _ in 0..<4 {
      _ = try await phone.engine.sync()
      _ = try await tablet.engine.sync()
    }

    #expect(try await phone.content() == tablet.content())
    #expect(Set(try await store.noteTitles().keys).isSuperset(of: ["second", "meanwhile", "tablet", "n0"]))
    for directory in [try await phone.directory(), try await tablet.directory()] {
      #expect(directory.lineage(of: [store.replica]) == [left, between, store.replica])
      #expect(Set(directory.replicas.filter { $0.state == .active }.map(\.replica)) == [store.replica, tabletStore.replica])
    }
    #expect(try await phone.engine.upload() == .nothingToUpload)
    #expect(try await tablet.engine.upload() == .nothingToUpload)
  }

  @Test("should lead every id it ever had to the one it has now, in whichever vault it is")
  func shouldKeepItsLineage() async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    var ids = [store.replica]
    _ = try await world.started(store, as: "phone-restored", to: first).uploaded()
    ids.append(store.replica)
    for vault in [second, third] {
      let phone = try await world.started(store, as: "phone", to: vault)
      ids.append(store.replica)
      _ = try await phone.uploaded()
      try await expectChain(ids, in: phone)
    }
    #expect(Set(ids).count == 4)
  }

  @Test("should put everything it sent into its next base, so compaction in the new vault loses nothing")
  func shouldCompactWhatItRelayed() async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    let content = try await store.content()
    let phone = try await world.started(store, as: "phone", to: second, configuration: SyncConfiguration(compactionAge: .zero, compactionInterval: .zero))
    _ = try await phone.uploaded()

    guard case .compacted(_, let segments, _) = try await phone.engine.compact(force: true) else { throw SyncFixtureFailure("nothing was compacted") }

    #expect(segments > 0)
    #expect(try await world.sent(to: second).isEmpty)
    #expect(try await world.joined("laptop", to: second).content() == content)
  }

  @Test("should send a new vault what a build that kept no vault sent elsewhere, and nothing to the vault it is attached to")
  func shouldRecogniseAnOlderDatabase() async throws {
    let world = VaultChangeWorld()
    let store = try await syncedInFirst(world).phone
    let content = try await store.content()
    let forget = { try await store.write { try $0.database.execute(sql: "DELETE FROM sync_replica_vault") } }
    try await forget()
    let attached = try world.attached(store, as: "phone", to: first)
    #expect(try await attached.engine.start() == .alreadyRunning)
    #expect(try await attached.engine.upload() == .nothingToUpload)
    #expect(try await store.read { try ReplicaVaultTable.current(in: $0.database) } == first)

    try await forget()
    let phone = try await world.started(store, as: "phone", to: second)
    _ = try await phone.uploaded()

    #expect(try await world.joined("laptop", to: second).content() == content)
  }

  @Test("should leave out the classes the new storage refuses, so the rest still goes, and keep them here")
  func shouldLeaveOutRefusedClasses() async throws {
    var world = VaultChangeWorld()
    world.storages[second] = InMemoryStorageProvider(classPolicy: .iCloud)
    let store = try await syncedInFirst(world).phone
    let weight = EntityRef(kind: SyncFixture.vital, key: ReplicaFixture.key("weight"))
    let there = try await world.started(store, as: "phone", to: first)
    try await store.write { transaction in _ = try transaction.set(weight, ["value": .int(72)]) }
    _ = try await there.uploaded()

    let phone = try await world.started(store, as: "phone", to: second)
    _ = try await phone.uploaded()

    #expect(try await !world.sent(to: second).contains { $0.entity == SyncFixture.vital })
    #expect(try await world.joined("laptop", to: second).store.noteTitles() == store.noteTitles())
    #expect(try await store.read { try $0.state(of: weight) } != nil)
  }

  @Test("should send a kind only a newer build declares where every class is taken, and leave it here elsewhere", arguments: [StorageClassPolicy.unrestricted, .iCloud])
  func shouldRelayUndeclaredKinds(_ policy: StorageClassPolicy) async throws {
    var world = VaultChangeWorld()
    world.storages[second] = InMemoryStorageProvider(classPolicy: policy)
    let message = EntityRef(kind: SyncFixture.message, key: ReplicaFixture.key("m1"))
    let tablet = try await world.started(try world.open("tablet", registry: SyncFixture.richRegistry), as: "tablet", to: first)
    try await tablet.store.write { transaction in _ = try transaction.append(message, item: ["text": "hello"]) }
    try await tablet.writeNotes(1)
    _ = try await tablet.uploaded()
    let phone = try await world.joined("phone", to: first)

    _ = try await world.started(phone.store, as: "phone", to: second).uploaded()

    let laptop = try await world.joined("laptop", to: second, registry: SyncFixture.richRegistry)
    let arrived = try await laptop.store.read { try $0.state(of: message) } != nil
    #expect(arrived == (policy == .unrestricted))
    #expect(try await laptop.store.noteTitles() == ["n0": "Title 0"])
  }
}

extension SyncVaultChangeTests {
  private static func blobWorld(_ target: BlobWatchingProvider) -> VaultChangeWorld {
    var world = VaultChangeWorld()
    world.storages[second] = target
    return world
  }

  /// The phone put `count` receipts with images in the first vault; the tablet has read them and fetched the first image.
  private static func receipts(_ count: Int, in world: VaultChangeWorld) async throws -> (phone: VaultStore, tablet: VaultStore, images: [BlobID]) {
    let phone = try await world.started(try world.open("phone", registry: BlobFixture.registry), as: "phone", to: first)
    var images: [BlobID] = []
    for index in 0..<count {
      let id = try await phone.blobs.put(BlobFixture.content(3_000, seed: UInt64(index)))
      try await phone.setImage("r\(index)", id)
      images.append(id)
    }
    _ = try await phone.uploaded()
    let tablet = try await world.joined("tablet", to: first, registry: BlobFixture.registry)
    _ = try await tablet.fetched(try #require(images.first))
    return (phone.store, tablet.store, images)
  }

  @Test("should put every blob it holds in the new vault before the changes that name them, however many there are", arguments: [2, SyncBlobUploader.blobsListedOneByOne + 3])
  func shouldBringItsBlobs(_ count: Int) async throws {
    let target = BlobWatchingProvider()
    let world = Self.blobWorld(target)
    let (store, _, images) = try await Self.receipts(count, in: world)
    let phone = try await world.started(store, as: "phone", to: second)
    target.failPuts(under: VaultPath.blobsPrefix)
    await #expect(throws: SyncError.self) { try await phone.engine.upload() }
    #expect(try await world.sent(to: second).isEmpty)
    target.failPuts(under: nil)

    _ = try await phone.uploaded()

    let laptop = try await world.joined("laptop", to: second, registry: BlobFixture.registry)
    #expect(try await laptop.images().count == count)
    for (index, id) in images.enumerated() {
      #expect(try await laptop.fetched(id) == BlobFixture.content(3_000, seed: UInt64(index)))
      #expect(try await phone.blobs.status(of: id) == .stored)
    }
  }

  @Test("should bring the blobs a device only fetched, and put none another device brought already")
  func shouldBringFetchedBlobsOnce() async throws {
    let target = BlobWatchingProvider()
    let world = Self.blobWorld(target)
    let (phoneStore, tabletStore, images) = try await Self.receipts(2, in: world)

    let tablet = try await world.started(tabletStore, as: "tablet", to: second)
    _ = try await tablet.engine.sync()
    #expect(try await target.blobKeys(images[0]).count == 1)
    #expect(try await target.blobKeys(images[1]).isEmpty)
    let puts = target.blobPuts

    let phone = try await world.started(phoneStore, as: "phone", to: second)
    _ = try await phone.engine.sync()

    #expect(try await phone.fetched(images[1]) == BlobFixture.content(3_000, seed: 1))
    #expect(Set(target.blobPuts.dropFirst(puts.count)) == Set(try await target.blobKeys(images[1])))
    #expect(try await tablet.fetched(images[1]) == BlobFixture.content(3_000, seed: 1))
  }

  @Test("should put again in the new vault a blob it had deleted from the last one, once a change names it")
  func shouldRestoreADeletedBlob() async throws {
    let target = BlobWatchingProvider()
    let world = Self.blobWorld(target)
    let (store, _, images) = try await Self.receipts(1, in: world)
    try await store.write { transaction in
      var row = try #require(try SyncBlobTable.load(images[0], in: transaction.database))
      row.state = .deleted
      row.deleted = 1
      try SyncBlobTable.save(row, in: transaction.database)
    }

    _ = try await world.started(store, as: "phone", to: second).uploaded()

    #expect(try await target.blobKeys(images[0]).count == 1)
  }
}

@Suite("Vault change properties", TestTimeLimit.property)
struct SyncVaultChangePropertyTests {
  private struct Device {
    let name: String
    let store: VaultStore
    var harness: SyncHarness
    var vault: VaultID
  }

  /// Devices write, sync, compact, change vaults and crash at any step, then all meet in one vault.
  @Test("should lose and invent nothing while devices change vaults, also when they crash on the way")
  func shouldLoseNothing() async throws {
    try await forAll(iterations: 12) { generator in
      let world = VaultChangeWorld()
      let vaults = [first, second, third]
      var written = VaultState()
      var devices: [Device] = []
      for name in ["phone", "tablet", "laptop"] {
        let vault = generator.pick(from: vaults)
        let store = try SyncFixture.open()
        devices.append(Device(name: name, store: store, harness: try await world.started(store, as: name, to: vault), vault: vault))
      }
      for _ in 0..<generator.int(in: 8...24) {
        let index = generator.int(in: 0...(devices.count - 1))
        let device = devices[index]
        switch generator.int(in: 0...9) {
        case 0...3:
          let ref = EntityRef(kind: generator.pick(from: [SyncFixture.note, SyncFixture.vital]), key: ReplicaFixture.key("k\(generator.int(in: 0...5))"))
          let (value, purges) = (Int64(generator.int(in: 0...99)), generator.chance(0.1))
          let record = try? await device.store.write { transaction in
            purges ? try transaction.purge(ref) : try transaction.set(ref, ref.kind == SyncFixture.note ? ["title": .int(value)] : ["value": .int(value)])
          }
          if let record { written.apply(record, registry: SyncFixture.registry) }
        case 4...5: _ = try await device.harness.engine.sync()
        case 6: _ = try await device.harness.engine.compact(force: true)
        case 7:
          let crashing = try world.attached(device.store, as: device.name, to: device.vault, crashAt: generator.pick(from: SyncUploadStep.allCases))
          _ = try await crashing.engine.start()
          _ = try? await crashing.engine.upload()
          devices[index].harness = try await world.started(device.store, as: device.name, to: device.vault)
        default:
          if generator.chance(0.5) {
            let step = generator.pick(from: ReplicaLifecycleStep.allCases)
            _ = try? await world.attached(device.store, as: device.name, to: generator.pick(from: vaults), lifecycleCrashAt: step).engine.start()
          }
          devices[index].vault = generator.pick(from: vaults)
          devices[index].harness = try await world.started(device.store, as: device.name, to: devices[index].vault)
        }
      }
      let meeting = generator.pick(from: vaults)
      for index in devices.indices { devices[index].harness = try await world.started(devices[index].store, as: devices[index].name, to: meeting) }
      for _ in 0..<6 {
        for device in devices { _ = try await device.harness.engine.sync() }
      }
      let expected = written.retained(registry: SyncFixture.registry).digest
      for device in devices {
        try #require(try await device.harness.content() == expected)
        try #require(try await device.harness.pendingLines().isEmpty)
        let active = Set(try await device.harness.directory().replicas.filter { $0.state == .active }.map(\.replica))
        try #require(active.isSuperset(of: devices.map(\.store.replica)))
      }
      let newcomer = try await world.joined("newcomer", to: meeting)
      try #require(try await newcomer.content() == expected)
    }
  }
}
