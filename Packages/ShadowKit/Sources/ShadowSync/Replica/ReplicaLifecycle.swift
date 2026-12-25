import Foundation
import GRDB
import ShadowCore
import ShadowStore

public struct ReplicaDevice: Sendable, Equatable {
  public var name: String
  public var platform: String
  public var appVersion: String

  public init(name: String, platform: String, appVersion: String) {
    self.name = name
    self.platform = platform
    self.appVersion = appVersion
  }
}

public enum ReplicaBootstrap: Sendable, Equatable {
  case alreadyRunning
  case claimed(previous: ReplicaID?)
  case reminted(from: ReplicaID, reason: RemintReason)
}

enum ReplicaLifecycleStep: Sendable, Equatable, CaseIterable {
  case claimMinted
  case claimMarked
  case remintTokenRecorded
  case remintTokenClaimed
  case remintPrepared
  case remintMoved
  case remintDeclared
  case remintMarked
}

/// Not reentrant: the caller runs one lifecycle operation at a time per database.
public struct ReplicaLifecycle: Sendable {
  /// What the new replica of a re-mint has to send.
  private enum Carrying: Sendable {
    case unsent(RemintMode)
    /// `isAnother` leaves behind what belongs to the vault the database comes from.
    case vault(isAnother: Bool, admitting: @Sendable (SyncClass?) -> Bool)
  }

  private let store: VaultStore
  private let vault: VaultID
  private let marker: DeviceMarker
  private let device: ReplicaDevice
  private let wallClock: @Sendable () -> Date
  private let makeReplicaID: @Sendable () -> ReplicaID
  private let checkpoint: @Sendable (ReplicaLifecycleStep) throws(ReplicaLifecycleError) -> Void

  public init(
    store: VaultStore,
    vault: VaultID,
    marker: DeviceMarker,
    device: ReplicaDevice,
    wallClock: @escaping @Sendable () -> Date = { Date() },
    makeReplicaID: @escaping @Sendable () -> ReplicaID = { ReplicaID(UUID.v7()) }
  ) {
    self.init(store: store, vault: vault, marker: marker, device: device, wallClock: wallClock, makeReplicaID: makeReplicaID) { _ throws(ReplicaLifecycleError) in }
  }

  init(
    store: VaultStore,
    vault: VaultID,
    marker: DeviceMarker,
    device: ReplicaDevice,
    wallClock: @escaping @Sendable () -> Date,
    makeReplicaID: @escaping @Sendable () -> ReplicaID,
    checkpoint: @escaping @Sendable (ReplicaLifecycleStep) throws(ReplicaLifecycleError) -> Void
  ) {
    self.store = store
    self.vault = vault
    self.marker = marker
    self.device = device
    self.wallClock = wallClock
    self.makeReplicaID = makeReplicaID
    self.checkpoint = checkpoint
  }

  public static var migrations: [StoreMigration] {
    [ReplicaHistory.migration, ReplicaLifecyclePhase.migration, ReplicaHistory.completionMigration, ReplicaVaultTable.migration, ReplicaAttachTable.migration]
  }

  /// In another vault than this database last synced with, it continues as a new replica that sends everything the database holds of the classes `admits`
  /// accepts (nil for a kind the registry does not declare), whatever the last vault got of it; `leaving` runs in the transaction that crosses over, so a crash
  /// leaves the database wholly in one vault. In the same vault only what is unsent goes out, however often it is attached again.
  public func bootstrap(
    admitting admits: @escaping @Sendable (SyncClass?) -> Bool = { _ in true }, leaving: @escaping @Sendable (Database) throws -> Void = { _ in }
  ) async throws(ReplicaLifecycleError) -> ReplicaBootstrap {
    let phase = try await currentPhase()
    let status = marker.status(vault: vault, replica: store.replica)
    guard status != .unreadable else { throw .markerUnavailable }
    switch phase {
    case .fresh:
      return try await claim(previous: Self.previous(status), from: phase)
    case .claiming(_, let previous) where status == .matches:
      try await finishClaim()
      return .claimed(previous: previous)
    case .claiming:
      return try await claim(previous: Self.previous(status), from: phase)
    case .claimed(let replica), .preparing(let replica, _, _, _), .moving(let replica, _, _, _):
      if try await belongsHere(phase, status) { return try await resume(phase, status) }
      let vault = vault
      _ = try await move(reason: .vaultChanged, carrying: .vault(isAnother: true, admitting: admits), from: phase) { db in
        try ReplicaVaultTable.enter(vault, in: db)
        try leaving(db)
      }
      return .reminted(from: phase.retiring ?? replica, reason: .vaultChanged)
    }
  }

  /// A database whose last build kept no vault belongs to the one whose marker names it; without that sign it is taken to come from another vault, since sending a
  /// vault its own changes again costs only the sending.
  private func belongsHere(_ phase: ReplicaLifecyclePhase, _ status: DeviceMarkerStatus) async throws(ReplicaLifecycleError) -> Bool {
    if let current = try await read({ try ReplicaVaultTable.current(in: $0.database) }) { return current == vault }
    guard status == .matches || phase.token.map({ status == .other($0) }) ?? false, let claimed = phase.retiring ?? phase.replica else { return false }
    let vault = vault
    try await write { try ReplicaVaultTable.claim(claimed, in: vault, $0.database) }
    return true
  }

  private func resume(_ phase: ReplicaLifecyclePhase, _ status: DeviceMarkerStatus) async throws(ReplicaLifecycleError) -> ReplicaBootstrap {
    let replica = store.replica
    let reason: RemintReason
    switch phase {
    // A change of vault given up before it crossed over left this replica as it was.
    case .claimed where status == .matches, .preparing(_, _, _, .vaultChanged) where status == .matches:
      try await write { transaction in
        try ReplicaDirectory.declareActive(replica, name: device.name, platform: device.platform, createdMillis: millis, in: &transaction)
        try ReplicaLifecyclePhase.claimed(replica).save(transaction.database)
      }
      return .alreadyRunning
    case .moving(_, let retiring, let token, let started) where status == .matches || status == .other(token):
      try await finishMove()
      return .reminted(from: retiring, reason: started)
    case .preparing(_, _, _, let started) where started != .vaultChanged:
      reason = started
    case .fresh, .claiming, .claimed, .preparing, .moving:
      reason = Self.copiedReason(status)
    }
    _ = try await move(reason: reason, carrying: .unsent(.keepState), from: phase)
    return .reminted(from: phase.retiring ?? replica, reason: reason)
  }

  public func selfCheck(listing: [ObjectKey]) async throws(ReplicaLifecycleError) -> ReplicaSelfCheckVerdict {
    try await selfCheck(listing: listing, attached: nil)
  }

  /// `attached` is the replica the database was attached as and what the storage lists of it, while that is still to be settled.
  func selfCheck(listing: [ObjectKey], attached: (replica: ReplicaID, listing: [ObjectKey])?) async throws(ReplicaLifecycleError) -> ReplicaSelfCheckVerdict {
    let replica = store.replica
    let (phase, retired, history, missesUploads) = try await read { transaction in
      let db = transaction.database
      return (
        try ReplicaLifecyclePhase.load(db), ReplicaDirectory.isRetired(try transaction.state(of: SyncKernelSchema.replicaRef(replica))),
        try ReplicaHistory.uploads(of: replica, in: db),
        try attached.map { !ReplicaUploadHistory(listed: $0.listing).contains(try ReplicaHistory.kept(of: $0.replica, in: db)) } ?? false
      )
    }
    try requireMatching(phase, replica)
    guard case .claimed = phase else { throw .bootstrapRequired }
    let status = marker.status(vault: vault, replica: replica)
    return ReplicaSelfCheck.evaluate(
      ReplicaSelfCheckInput(replica: replica, marker: status, isRetired: retired, listed: listing, history: history, isAtAnotherCopy: missesUploads))
  }

  /// `also` runs in the transaction that moves the store to the new id.
  public func remint(
    reason: RemintReason, mode: RemintMode = .keepState, also: @escaping @Sendable (Database) throws -> Void = { _ in }
  ) async throws(ReplicaLifecycleError) -> ReplicaID {
    let phase = try await currentPhase()
    guard case .claimed = phase else { throw .bootstrapRequired }
    return try await move(reason: reason, carrying: .unsent(mode), from: phase, also: also)
  }

  /// At another copy of the same vault, which lacks what this database sent: it continues as a new replica that sends everything the database holds of the classes
  /// `admits` accepts, as after a change of vault, but forgets nothing.
  func remintRelayingVault(
    admitting admits: @escaping @Sendable (SyncClass?) -> Bool, also: @escaping @Sendable (Database) throws -> Void = { _ in }
  ) async throws(ReplicaLifecycleError) -> ReplicaID {
    let phase = try await currentPhase()
    guard case .claimed = phase else { throw .bootstrapRequired }
    return try await move(reason: .vaultMoved, carrying: .vault(isAnother: false, admitting: admits), from: phase, also: also)
  }

  public func retire(_ other: ReplicaID, successor: ReplicaID? = nil) async throws(ReplicaLifecycleError) {
    guard other != store.replica else { throw .retiringCurrentReplica(other) }
    try await write { transaction in try ReplicaDirectory.retire(other, successor: successor, in: &transaction) }
  }

  public func directory() async throws(ReplicaLifecycleError) -> ReplicaDirectory {
    try await read { transaction in try ReplicaDirectory.read(in: transaction) }
  }

  public func manifest(applied: [ReplicaID: StreamPoint]) async throws(ReplicaLifecycleError) -> ReplicaManifest {
    let replica = store.replica
    let (head, base) = try await read { transaction in
      (try ReplicaHistory.head(of: replica, in: transaction.database), try ReplicaHistory.currentBase(of: replica, in: transaction.database))
    }
    return ReplicaManifest(
      replica: replica, deviceName: device.name, platform: device.platform, appVersion: device.appVersion, schema: store.registry.version, head: head, base: base,
      applied: applied.filter { $0.key != replica }, updatedMillis: millis)
  }

  private func currentPhase() async throws(ReplicaLifecycleError) -> ReplicaLifecyclePhase {
    let phase = try await read { try ReplicaLifecyclePhase.load($0.database) }
    try requireMatching(phase, store.replica)
    return phase
  }

  private func requireMatching(_ phase: ReplicaLifecyclePhase, _ replica: ReplicaID) throws(ReplicaLifecycleError) {
    guard let expected = phase.replica, expected != replica else { return }
    throw .corruptState("the lifecycle belongs to replica \(expected) but the store writes as \(replica)")
  }

  /// The id a replica syncs under is minted here, never inherited from the file, so a database copied before its claim finishes cannot share an id.
  private func claim(previous: ReplicaID?, from phase: ReplicaLifecyclePhase) async throws(ReplicaLifecycleError) -> ReplicaBootstrap {
    let replica = try mint(avoiding: [store.replica])
    try await transfer(to: replica, carrying: .unsent(.keepState), expecting: phase, recording: .claiming(replica: replica, previous: previous))
    try checkpoint(.claimMinted)
    try claimMarker(replica)
    try checkpoint(.claimMarked)
    try await finishClaim()
    return .claimed(previous: previous)
  }

  private func finishClaim() async throws(ReplicaLifecycleError) {
    let replica = store.replica
    try await write { transaction in
      try ReplicaDirectory.declareActive(replica, name: device.name, platform: device.platform, createdMillis: millis, in: &transaction)
      try saveClaimed(replica, in: transaction.database)
    }
  }

  private func saveClaimed(_ replica: ReplicaID, in db: Database) throws {
    try ReplicaLifecyclePhase.claimed(replica).save(db)
    try ReplicaVaultTable.claim(replica, in: vault, db)
  }

  private func move(
    reason: RemintReason, carrying: Carrying, from start: ReplicaLifecyclePhase, also: @escaping @Sendable (Database) throws -> Void = { _ in }
  ) async throws(ReplicaLifecycleError) -> ReplicaID {
    let current = store.replica
    let retiring = reason == .vaultChanged ? current : start.retiring ?? current
    let status = marker.status(vault: vault, replica: current)
    guard status != .unreadable else { throw .markerUnavailable }
    let replica = try mint(avoiding: [current, retiring])
    var phase = start
    let token: ReplicaID
    if status == .matches {
      token = current
    } else {
      let preparing = ReplicaLifecyclePhase.preparing(replica: current, retiring: retiring, token: replica, reason: reason)
      try await write { transaction in
        guard try ReplicaLifecyclePhase.load(transaction.database) == start else { throw ReplicaLifecycleError.concurrentChange }
        try preparing.save(transaction.database)
      }
      phase = preparing
      try checkpoint(.remintTokenRecorded)
      try claimMarker(replica)
      try checkpoint(.remintTokenClaimed)
      token = replica
    }
    try checkpoint(.remintPrepared)
    try await transfer(
      to: replica, carrying: carrying, expecting: phase, recording: .moving(replica: replica, retiring: retiring, token: token, reason: reason), also: also)
    try checkpoint(.remintMoved)
    try await finishMove()
    return replica
  }

  /// Retires the replica this database moved on from and the one it left here when it last went to another vault. After a change of vault the directory names only
  /// this database's own earlier replicas, and each must lead to this one, since the content may name any of them.
  private func finishMove() async throws(ReplicaLifecycleError) {
    let replica = store.replica
    try await write { transaction in
      let phase = try ReplicaLifecyclePhase.load(transaction.database)
      var earlier = Set([phase.retiring, try ReplicaVaultTable.claimed(in: transaction.database)[vault]].compactMap { $0 })
      if case .moving(_, _, _, .vaultChanged) = phase {
        earlier.formUnion(try ReplicaDirectory.read(in: transaction).replicas.filter { $0.state == .active && $0.replica != replica }.map(\.replica))
      }
      for replaced in earlier.sorted() { try ReplicaDirectory.retire(replaced, successor: replica, in: &transaction) }
      try ReplicaDirectory.declareActive(replica, name: device.name, platform: device.platform, createdMillis: millis, in: &transaction)
    }
    try checkpoint(.remintDeclared)
    try claimMarker(replica)
    try checkpoint(.remintMarked)
    try await write { transaction in try saveClaimed(replica, in: transaction.database) }
  }

  private func transfer(
    to replica: ReplicaID,
    carrying: Carrying,
    expecting phase: ReplicaLifecyclePhase,
    recording next: ReplicaLifecyclePhase,
    also: @escaping @Sendable (Database) throws -> Void = { _ in }
  ) async throws(ReplicaLifecycleError) {
    let record: @Sendable (Database) throws -> Void = { db in
      guard try ReplicaLifecyclePhase.load(db) == phase else { throw ReplicaLifecycleError.concurrentChange }
      try next.save(db)
      try also(db)
    }
    do {
      switch carrying {
      case .unsent(let mode): try await store.remint(to: replica, mode: mode, also: record)
      case .vault(isAnother: false, let admits):
        try await store.remintRelayingVault(to: replica, forgetting: { _ in false }, admitting: admits, also: record)
      case .vault(isAnother: true, let admits):
        let current = store.replica
        let own = try await store.read { transaction in
          let claimed = try ReplicaVaultTable.claimed(in: transaction.database).values
          return Set(try ReplicaDirectory.read(in: transaction).lineage(of: Set(claimed).union([current])).map(SyncKernelSchema.replicaRef))
        }
        try await store.remintRelayingVault(to: replica, forgetting: { SyncKernelSchema.staysInVault($0, keeping: own) }, admitting: admits, also: record)
      }
    } catch {
      throw ReplicaLifecycleError(converting: error)
    }
  }

  private func mint(avoiding used: [ReplicaID]) throws(ReplicaLifecycleError) -> ReplicaID {
    let replica = makeReplicaID()
    guard !used.contains(replica) else { throw .replicaReused(replica) }
    return replica
  }

  private func claimMarker(_ replica: ReplicaID) throws(ReplicaLifecycleError) {
    do {
      try marker.claim(vault: vault, replica: replica)
    } catch {
      throw .marker(error)
    }
  }

  private var millis: Int64 {
    max(0, Int64((wallClock().timeIntervalSince1970 * 1_000).rounded(.down)))
  }

  private static func previous(_ status: DeviceMarkerStatus) -> ReplicaID? {
    guard case .other(let replica) = status else { return nil }
    return replica
  }

  private static func copiedReason(_ status: DeviceMarkerStatus) -> RemintReason {
    guard case .other(let replica) = status else { return .markerMissing }
    return .markerNamesOther(replica)
  }

  private func read<T: Sendable>(_ body: @Sendable (ReadTransaction) throws -> T) async throws(ReplicaLifecycleError) -> T {
    do {
      return try await store.read(body)
    } catch {
      throw ReplicaLifecycleError(converting: error)
    }
  }

  private func write<T: Sendable>(_ body: @Sendable (inout WriteTransaction) throws -> T) async throws(ReplicaLifecycleError) -> T {
    do {
      return try await store.write(body)
    } catch {
      throw ReplicaLifecycleError(converting: error)
    }
  }
}
