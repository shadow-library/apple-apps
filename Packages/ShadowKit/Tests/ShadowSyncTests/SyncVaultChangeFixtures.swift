import Foundation
import ShadowCore
import ShadowKeychain
import ShadowStore
import ShadowTestSupport

@testable import ShadowSync

/// Two vaults, each at its own storage, and devices that sync with one of them after the other; every device keeps one store and one keychain throughout.
struct VaultChangeWorld {
  static let first = SyncFixture.vault
  static let second = vault("vault-two")
  static let third = vault("vault-three")

  let keychain = InMemoryKeychain()
  let directory = BlobDirectory()
  var storages: [VaultID: any StorageProvider] = [
    Self.first: InMemoryStorageProvider(), Self.second: InMemoryStorageProvider(), Self.third: InMemoryStorageProvider(),
  ]

  static func vault(_ name: String) -> VaultID {
    guard let vault = VaultID(name) else { preconditionFailure("fixture vault id is valid") }
    return vault
  }

  func storage(_ vault: VaultID) throws -> any StorageProvider {
    guard let storage = storages[vault] else { throw SyncFixtureFailure("\(vault) has no storage") }
    return storage
  }

  func open(_ device: String, registry: SchemaRegistry = SyncFixture.registry) throws -> VaultStore {
    try SyncFixture.open(.file(directory.database(device)), registry: registry)
  }

  /// What attaching the device to `vault` gives it: an engine not yet started, and the vault's key when this is the vault's first device.
  func attached(
    _ store: VaultStore, as device: String, to vault: VaultID, configuration: SyncConfiguration = .init(), crashAt step: SyncUploadStep? = nil,
    lifecycleCrashAt lifecycleStep: ReplicaLifecycleStep? = nil
  ) throws -> SyncHarness {
    let harness = SyncHarness(
      store: store, provider: try storage(vault), keychain: keychain, vault: vault, device: device, configuration: configuration, crashAt: step,
      lifecycleCrashAt: lifecycleStep)
    keychain.deliver()
    try harness.ring.refresh()
    if harness.ring.keyIDs.isEmpty { _ = try harness.ring.createKey() }
    return harness
  }

  func started(_ store: VaultStore, as device: String, to vault: VaultID, configuration: SyncConfiguration = .init()) async throws -> SyncHarness {
    let harness = try attached(store, as: device, to: vault, configuration: configuration)
    _ = try await harness.engine.start()
    return harness
  }

  /// A new device's own store, joined to `vault` and caught up with it.
  func joined(_ device: String, to vault: VaultID, registry: SchemaRegistry = SyncFixture.registry) async throws -> SyncHarness {
    let harness = try await started(try open(device, registry: registry), as: device, to: vault)
    _ = try await harness.engine.sync()
    return harness
  }

  func ring(of vault: VaultID, on device: String = "reader") throws -> KeyRing {
    let ring = KeyRing(vault: vault, store: keychain.device(device).store(service: "keys", scope: .synced))
    keychain.deliver()
    try ring.refresh()
    return ring
  }

  /// Every record in the vault's segments, one per line as stored.
  func sent(to vault: VaultID) async throws -> [ChangeRecord] {
    try await SyncPlant.records(in: try storage(vault), ring: try ring(of: vault))
  }
}

extension SyncHarness {
  /// The app's part of the merged state, clocks included: what two devices of one vault must agree on whatever replicas wrote it.
  func content() async throws -> String {
    try await store.content()
  }

  func directory() async throws -> ReplicaDirectory {
    try await lifecycle.directory()
  }
}

extension VaultStore {
  func content() async throws -> String {
    var content = VaultState()
    for record in try await loadState(.vault).records(schema: registry.version) where !SyncKernelSchema.kinds.contains(record.entity) {
      content.apply(record, registry: registry)
    }
    return content.digest
  }

  func setNote(_ key: String, _ title: String) async throws {
    try await write { transaction in _ = try transaction.set(EntityRef(kind: SyncFixture.note, key: ReplicaFixture.key(key)), ["title": .string(title)]) }
  }

  func noteTitles() async throws -> [String: String] {
    try await read { transaction in
      var titles: [String: String] = [:]
      for (ref, state) in try transaction.states(ofKind: SyncFixture.note) {
        guard case .record(let record) = state, let title = record[field: "title"]?.value.stringValue else { continue }
        titles[ref.key.rawValue] = title
      }
      return titles
    }
  }
}

/// One change as a file carries it, so a change sent twice shows.
struct SentChange: Hashable {
  let ref: EntityRef
  let clock: HLCTimestamp

  init(_ record: ChangeRecord) {
    ref = record.ref
    clock = record.clock
  }
}
