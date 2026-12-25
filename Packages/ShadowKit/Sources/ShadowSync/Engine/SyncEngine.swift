import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Synchronization

enum SyncUploadStep: Sendable, Equatable, CaseIterable {
  case outboxSaved
  case putDone
  case recorded
  case dropped
}

struct SyncPendingChange: Sendable {
  let sequence: Int64
  let line: Data
  let record: ChangeRecord
}

struct SyncSettledUploads: Sendable {
  let replica: ReplicaID
  let key: VaultKey
  let listing: [StorageObject]
  let uploaded: [StreamPoint]
  let reminted: Bool
}

enum SyncSettleResult: Sendable {
  case settled(SyncSettledUploads)
  case postponed
  case awaitingKey(floor: KeyID?)
}

public actor SyncEngine {
  static let maximumRemintsPerUpload = 3
  static let highestReplica = ReplicaID(UUID(uuid: (0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF)))

  private enum Readiness {
    case notStarted
    case started
    case resumeRequired
  }

  private let store: VaultStore
  private let provider: any StorageProvider
  private let vault: VaultID
  private let ring: KeyRing
  private let lifecycle: ReplicaLifecycle
  private let trustedClock: TrustedClock
  private let configuration: SyncConfiguration
  private let wallClock: @Sendable () -> Date
  private let checkpoint: @Sendable (SyncUploadStep) async throws(SyncError) -> Void
  private let downloadCheckpoint: @Sendable (SyncDownloadStep) throws(SyncError) -> Void
  private let compactionCheckpoint: @Sendable (SyncCompactionStep) async throws(SyncError) -> Void
  private let adoptionCheckpoint: @Sendable (SyncAdoptionStep) async throws(SyncError) -> Void
  private let moveCheckpoint: @Sendable (SyncMoveKernelStep) async throws(SyncError) -> Void
  private let publicFloor: @Sendable () async throws(SyncError) -> HLCTimestamp?
  private var readiness = Readiness.notStarted
  private var unsupportedFiles: [SyncFileID: Int] = [:]
  private var isBusy = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private let halted = Mutex(false)

  public nonisolated var replica: ReplicaID { store.replica }

  /// Stops uploading for good, even in the middle of a call: no further segment, base or saved upload is put, and the put already issued finishes. What is
  /// not put stays pending in the store for a later engine on it.
  public nonisolated func halt() {
    halted.withLock { $0 = true }
  }

  public nonisolated var isHalted: Bool { halted.withLock { $0 } }

  public private(set) var deviceClock = SyncDeviceClock.unchecked
  public private(set) var backupExclusionFailure: StoreError?

  /// Open `store` with `SyncEngine.wallClock(preferring:device:)` over this `trustedClock`, or uploads stop with `storeClockUntrusted`.
  public init(
    store: VaultStore,
    provider: any StorageProvider,
    vault: VaultID,
    ring: KeyRing,
    lifecycle: ReplicaLifecycle,
    trustedClock: TrustedClock,
    configuration: SyncConfiguration = .init(),
    wallClock: @escaping @Sendable () -> Date = { Date() }
  ) {
    let publicFloor: @Sendable () async throws(SyncError) -> HLCTimestamp? = { () async throws(SyncError) in
      do throws(StoreError) {
        return try await store.publicClockFloor()
      } catch {
        throw SyncError(converting: error)
      }
    }
    self.init(
      store: store, provider: provider, vault: vault, ring: ring, lifecycle: lifecycle, trustedClock: trustedClock, configuration: configuration, wallClock: wallClock,
      publicFloor: publicFloor
    ) { _ throws(SyncError) in }
  }

  init(
    store: VaultStore,
    provider: any StorageProvider,
    vault: VaultID,
    ring: KeyRing,
    lifecycle: ReplicaLifecycle,
    trustedClock: TrustedClock,
    configuration: SyncConfiguration,
    wallClock: @escaping @Sendable () -> Date,
    publicFloor: @escaping @Sendable () async throws(SyncError) -> HLCTimestamp?,
    checkpoint: @escaping @Sendable (SyncUploadStep) async throws(SyncError) -> Void,
    downloadCheckpoint: @escaping @Sendable (SyncDownloadStep) throws(SyncError) -> Void = { _ throws(SyncError) in },
    compactionCheckpoint: @escaping @Sendable (SyncCompactionStep) async throws(SyncError) -> Void = { _ async throws(SyncError) in },
    adoptionCheckpoint: @escaping @Sendable (SyncAdoptionStep) async throws(SyncError) -> Void = { _ async throws(SyncError) in },
    moveCheckpoint: @escaping @Sendable (SyncMoveKernelStep) async throws(SyncError) -> Void = { _ async throws(SyncError) in }
  ) {
    self.store = store
    self.provider = provider
    self.vault = vault
    self.ring = ring
    self.lifecycle = lifecycle
    self.trustedClock = trustedClock
    self.configuration = configuration
    self.wallClock = wallClock
    self.checkpoint = checkpoint
    self.downloadCheckpoint = downloadCheckpoint
    self.compactionCheckpoint = compactionCheckpoint
    self.adoptionCheckpoint = adoptionCheckpoint
    self.moveCheckpoint = moveCheckpoint
    self.publicFloor = publicFloor
  }

  public static var migrations: [StoreMigration] {
    ReplicaLifecycle.migrations + [
      SyncEngineSchema.migration, SyncEngineSchema.heldMigration, SyncEngineSchema.compactionMigration, SyncEngineSchema.adoptionMigration, SyncEngineSchema.strayMigration,
      RecoveryCopies.migration, SyncMoveSchema.migration, SyncBlobTable.migration,
    ]
  }

  public static func wallClock(preferring trustedClock: TrustedClock, device: @escaping @Sendable () -> Date = { Date() }) -> @Sendable () -> Date {
    {
      guard case .estimate(let trusted) = trustedClock.now() else { return device() }
      return trusted
    }
  }

  public func start() async throws(SyncError) -> ReplicaBootstrap {
    await acquire()
    defer { release() }
    backupExclusionFailure = StorageAttachment.attach(store)
    return try await bootstrap()
  }

  public func upload() async throws(SyncError) -> SyncUploadOutcome {
    await acquire()
    defer { release() }
    return try await postponing(.postponed) { () async throws(SyncError) in try await performUpload() }
  }

  public func download() async throws(SyncError) -> SyncDownloadOutcome {
    await acquire()
    defer { release() }
    return try await postponing(Self.postponedDownload) { () async throws(SyncError) in try await performDownload() }
  }

  public func sync() async throws(SyncError) -> (download: SyncDownloadOutcome, upload: SyncUploadOutcome) {
    await acquire()
    defer { release() }
    let download = try await postponing(Self.postponedDownload) { () async throws(SyncError) in try await performDownload() }
    return (download, try await postponing(.postponed) { () async throws(SyncError) in try await performUpload() })
  }

  /// Compacts only a replica whose upload side is at rest, after the same self-check, clock check and passes `upload()` runs.
  public func compact(force: Bool = false) async throws(SyncError) -> SyncCompactionOutcome {
    await acquire()
    defer { release() }
    return try await postponing(.postponed) { () async throws(SyncError) in try await performCompaction(force: force) }
  }

  /// Takes over retired replicas' files so their prefixes can be removed, after the same self-check, clock check and passes `upload()` runs.
  public func adopt() async throws(SyncError) -> SyncAdoptionOutcome {
    await acquire()
    defer { release() }
    return try await postponing(.postponed) { () async throws(SyncError) in try await performAdoption() }
  }

  /// The notice read for this vault and not forgotten; nil also once the database continued as a new replica.
  public func recordedMove() async throws(SyncError) -> VaultMoveNotice? {
    await acquire()
    defer { release() }
    let (vault, ring) = (vault, ring)
    return try await read { try SyncMoveNoticeTable.notice(of: vault, keys: { ring.key($0) }, in: $0.database) }
  }

  /// The user's choice to stay at this location after a move: uploads resume here and this notice is not recorded again, but changes made at the new
  /// location never arrive and what is uploaded here from now on reaches only devices that stay too. A later, different notice is recorded afresh.
  /// Changes already relayed for the move stay queued and go up here under this replica's prefix; a device whose own records are among them re-mints once
  /// when it reads them, as for any collision.
  public func forgetMove() async throws(SyncError) {
    await acquire()
    defer { release() }
    let (replica, vault) = (store.replica, vault)
    try await write(as: replica) { try SyncMoveNoticeTable.ignore(vault, in: $0.database) }
  }

  /// Call before the owner attaches the database somewhere, at the same storage again or at another copy of its vault. The next self-check then compares the listing
  /// with what was sent, and a move notice read at an earlier storage no longer keeps uploads back; one that is where the database goes now is read again there.
  public static func prepareAttach(of store: VaultStore) async throws(StoreError) {
    let replica = store.replica
    try await store.write { transaction in
      try ReplicaAttachTable.note(try ReplicaHistory.sender(of: replica, in: transaction.database), in: transaction.database)
      try SyncMoveNoticeTable.forgetRead(transaction.database)
    }
  }

  /// The move re-mint `moveOut(from:)` or `followMove(_:from:admitting:)` made for `origin`, if it made one.
  public func moveRemint(of origin: ReplicaID) async throws(SyncError) -> SyncMoveRemint? {
    await acquire()
    defer { release() }
    return try await read { db in
      try SyncMoveRemintTable.load(origin: origin, role: .out, in: db.database) ?? SyncMoveRemintTable.load(origin: origin, role: .follow, in: db.database)
    }
  }

  /// Continues this database as a new replica for a move it starts here; nothing is uploaded or deleted. `origin` names the move: a second call returns the
  /// first call's re-mint, and a re-mint of another cause since `origin` was read does not stop this one.
  public func moveOut(from origin: ReplicaID) async throws(SyncError) -> SyncMoveRemint {
    await acquire()
    defer { release() }
    if let done = try await read({ try SyncMoveRemintTable.load(origin: origin, role: .out, in: $0.database) }) { return done }
    let replica = try await claimedForMove()
    try await refuseMoved()
    let directory = try await lifecycleCall { () async throws(ReplicaLifecycleError) in try await lifecycle.directory() }
    guard !directory.isRetired(replica) else { throw .replicaRetired(replica) }
    return try await remintForMove(replica, origin: origin, role: .out)
  }

  /// Joins the whole merged state into this replica's own writes and seals it as one base that fits `capabilities`, announced before it is returned so a
  /// self-check knows its parts. It refuses a state the upload clock check would correct and a change beyond the reader limit, since a base skips both.
  /// Calling it again seals what the own writes hold then.
  public func sealMoveBase(for capabilities: StorageCapabilities, partial recorded: Set<ReplicaID> = []) async throws(SyncError) -> SyncMoveBase {
    await acquire()
    defer { release() }
    let replica = try await claimedForMove()
    try await refuseMoved()
    if try await isClockCorrectionNeeded() {
      guard case .wrong(let skew) = deviceClock else { throw .storeClockUntrusted(skew: .zero) }
      throw .storeClockUntrusted(skew: skew)
    }
    try await storeCall { () async throws(StoreError) in try await store.adoptVaultState { try SyncReplicaGuard.require(replica, in: $0) } }
    let floor = try await raisedFloors(as: replica).key
    guard let key = try await writingKey(floor: floor) else { throw .awaitingKey(floor: floor) }
    let snapshot = try await storeCall { () async throws(StoreError) in try await store.ownSnapshot() }
    guard snapshot.replica == replica else { throw .replicaChanged }
    let partial = recorded.union(try await read { try SyncHeldTable.load($0.database) }.keys.map(\.replica))
    let base = try SyncMoveSealer.seal(
      snapshot, registry: store.registry, vault: vault, key: key, capabilities: capabilities, configuration: configuration, limit: try readerLimit(), partial: partial)
    let millis = millis
    let parts = base.parts.count
    try await write(as: replica) { transaction in
      let earlier = try ReplicaHistory.entries(of: replica, in: transaction.database).first { $0.isBase && $0.point == base.point }
      guard let earlier else { return try ReplicaHistory.announceBase(base.point, parts: parts, replica: replica, at: millis, in: transaction.database) }
      guard earlier.parts == parts else { throw SyncError.corruptState("an earlier base of the same content was split into other parts") }
    }
    return base
  }

  /// Records a moved base once every part has been read back intact at its new location.
  public func recordMoveBase(_ base: SyncMoveBase) async throws(SyncError) {
    await acquire()
    defer { release() }
    let millis = millis
    let parts = base.parts.count
    try await write(as: base.replica) { try ReplicaHistory.recordBase(base.point, parts: parts, replica: base.replica, at: millis, in: $0.database) }
  }

  /// Continues this database as a new replica after `notice`. First, once per notice, it relays every change of the merged state the moved base may lack, so
  /// the new replica uploads them at the new location unchanged; `policy` is that location's. `origin` names the move as for `moveOut(from:)`.
  public func followMove(_ notice: VaultMoveNotice, from origin: ReplicaID, admitting policy: StorageClassPolicy) async throws(SyncError) -> SyncMoveRemint {
    await acquire()
    defer { release() }
    if let done = try await read({ try SyncMoveRemintTable.load(origin: origin, role: .follow, in: $0.database) }) { return done }
    let replica = try await claimedForMove()
    let vault = vault
    if try await read({ try SyncMoveNoticeTable.load(vault, in: $0.database)?.requeued != true }) {
      let millis = millis
      let configuration = configuration
      _ = try await storeCall { () async throws(StoreError) in
        try await store.requeue(above: notice.frontier, admitting: { policy.admits($0.syncClass, under: configuration) }) { db in
          try SyncReplicaGuard.require(replica, in: db)
          guard try SyncMoveNoticeTable.load(vault, in: db)?.requeued != true else { throw SyncError.replicaChanged }
          try SyncMoveNoticeTable.markRequeued(vault, at: millis, in: db)
        }
      }
      try await moveCheckpoint(.requeued)
    }
    return try await remintForMove(replica, origin: origin, role: .follow)
  }

  /// For a follow, before the database goes on at `target`: a blob it put here after the mover had copied them all is not there, and waits to be put again.
  public func queueBlobs(missingFrom target: any StorageProvider) async throws(SyncError) {
    await acquire()
    defer { release() }
    guard let blobs = blobContext(at: target) else { return }
    let put = try await blobs.rows([.uploaded]).filter { blobs.files.exists($0.id) }
    guard !put.isEmpty else { return }
    let stored = try await blobs.storedBlobs()
    try await blobs.queue(put.filter { !stored.contains($0.id) })
  }

  private func claimedForMove() async throws(SyncError) -> ReplicaID {
    guard try await resume() else { throw .lifecycle(.markerUnavailable) }
    let replica = store.replica
    try await requireClaimed(replica)
    return replica
  }

  private func refuseMoved() async throws(SyncError) {
    let vault = vault
    guard try await !read({ try SyncMoveNoticeTable.refusesUploads(vault, in: $0.database) }) else { throw .vaultMoved }
  }

  private func remintForMove(_ replica: ReplicaID, origin: ReplicaID, role: SyncMoveRole) async throws(SyncError) -> SyncMoveRemint {
    var remints = 0
    guard try await remint(replica, reason: .vaultMoved, mode: .keepState, count: &remints, recording: (origin, role)) != nil else {
      throw .lifecycle(.markerUnavailable)
    }
    guard let done = try await read({ try SyncMoveRemintTable.load(origin: origin, role: role, in: $0.database) }) else {
      throw .corruptState("a move re-mint was not recorded")
    }
    return done
  }

  private static let postponedDownload = SyncDownloadOutcome(applied: [], held: [:], missingKeys: [:], reminted: false, postponed: true)

  private func postponing<T>(_ postponed: T, _ body: () async throws(SyncError) -> T) async throws(SyncError) -> T {
    do {
      return try await body()
    } catch {
      guard case .replicaChanged = error else { throw error }
      return postponed
    }
  }

  private func performCompaction(force: Bool) async throws(SyncError) -> SyncCompactionOutcome {
    guard case .settled(let settled) = try await settleUploads(), !settled.reminted else { return .postponed }
    let context = SyncCompactionContext(
      store: store, provider: provider, vault: vault, lifecycle: lifecycle, trustedClock: trustedClock, configuration: configuration, replica: settled.replica,
      key: settled.key, now: preferredNow, checkpoint: compactionCheckpoint
    ) { key, replica async throws(SyncError) in try await self.putManifest(sealedWith: key, as: replica) }
    let outcome = try await SyncCompactor(context: context).run(force: force, listing: settled.listing)
    if let blobs = blobContext(at: provider) { try await SyncBlobCollector(context: blobs, replica: settled.replica, lifecycle: lifecycle).run() }
    return outcome
  }

  /// The sync class this store's blobs carry: the most restricted class its registry declares.
  public nonisolated var blobSyncClass: SyncClass { .ofBlobs(in: store.registry) }

  public nonisolated func admitsBlobs(on policy: StorageClassPolicy) -> Bool {
    policy.admits(blobSyncClass, under: configuration)
  }

  /// The blob's local file, fetched from storage, verified and kept here when this device does not hold it yet. It does not wait for a running sync call.
  public func fetchBlob(_ id: BlobID) async throws(BlobError) -> URL {
    guard let blobs = blobContext(at: provider) else { throw .noDirectory }
    return try await SyncBlobFetcher(context: blobs).fetch(id)
  }

  private func blobContext(at provider: any StorageProvider) -> SyncBlobContext? {
    guard let directory = store.blobDirectory else { return nil }
    return SyncBlobContext(
      store: store, provider: provider, vault: vault, ring: ring, configuration: configuration, trustedClock: trustedClock, files: BlobFiles(directory: directory),
      now: preferredNow)
  }

  private func performAdoption() async throws(SyncError) -> SyncAdoptionOutcome {
    guard case .settled(let settled) = try await settleUploads(), !settled.reminted else { return .postponed }
    let replica = settled.replica
    let directory = try await lifecycleCall { () async throws(ReplicaLifecycleError) in try await lifecycle.directory() }
    let context = SyncAdoptionContext(
      store: store, provider: provider, vault: vault, ring: ring, lifecycle: lifecycle, configuration: configuration, replica: replica, directory: directory,
      limit: try readerLimit(), now: preferredNow, checkpoint: adoptionCheckpoint,
      upload: { () async throws(SyncError) -> Bool in
        guard case .settled(let again) = try await self.settleUploads(), !again.reminted, again.replica == replica else { return false }
        return true
      },
      compact: { () async throws(SyncError) -> SyncCompactionOutcome in
        guard self.store.replica == replica else { throw .replicaChanged }
        return try await self.performCompaction(force: true)
      },
      remint: { found async throws(SyncError) in try await self.remintOnCollision(replica, found: found) })
    return try await SyncAdopter(context: context).run()
  }

  private func remintOnCollision(_ replica: ReplicaID, found: ReplicaID) async throws(SyncError) {
    var remints = 0
    _ = try await remint(replica, reason: .replicaCollision(found: found), mode: .keepState, count: &remints)
  }

  private func performUpload() async throws(SyncError) -> SyncUploadOutcome {
    switch try await settleUploads() {
    case .postponed: return .postponed
    case .awaitingKey(let floor): return .awaitingKey(floor: floor)
    case .settled(let settled): return settled.uploaded.isEmpty ? .nothingToUpload : .uploaded(settled.uploaded)
    }
  }

  /// The replica is read once and passed to every step; only this call's own re-mints move it.
  private func settleUploads() async throws(SyncError) -> SyncSettleResult {
    guard !isHalted, try await resume() else { return .postponed }
    var replica = store.replica
    try await requireClaimed(replica)
    try await refuseMoved()
    try await refuseNewerSchema(as: replica)
    if let floor = configuration.schemaFloor { try await raiseSchemaFloor(to: floor, as: replica) }
    try await repairDroppedChanges(of: replica)
    var uploaded = try await finishInFlight(as: replica).map { [$0] } ?? []
    var remints = 0
    var corrected = false
    while true {
      let floor = try await raisedFloors(as: replica).key
      guard let key = try await writingKey(floor: floor) else { return .awaitingKey(floor: floor) }
      let (verdict, listing) = try await selfCheck(of: replica)
      switch verdict {
      case .postpone:
        return .postponed
      case .remint(let reason):
        guard let next = try await remint(replica, reason: reason, mode: .keepState, count: &remints, relaysVault: reason == .vaultMoved) else { return .postponed }
        replica = next
        continue
      case .pass:
        if try await attachedReplica() != nil { try await write(as: replica) { try ReplicaAttachTable.clear($0.database) } }
      }
      if provider.capabilities.reportsServerTime { try await putManifest(sealedWith: key, as: replica) }
      if try await isClockCorrectionNeeded(), !corrected {
        corrected = true
        guard let next = try await remint(replica, reason: .clockCorrected, mode: .rebuild, count: &remints) else { return .postponed }
        replica = next
        continue
      }
      if let blobs = blobContext(at: provider) { try await SyncBlobUploader(context: blobs).run(sealedWith: key) }
      uploaded += try await sendPending(sealedWith: key, as: replica)
      return .settled(SyncSettledUploads(replica: replica, key: key, listing: listing, uploaded: uploaded, reminted: remints > 0))
    }
  }

  /// Saves the floors it reads only while the database is claimed; before that it only reads them.
  public func minimumSchema() async throws(SyncError) -> Int? {
    do {
      return try await raisedFloors(as: store.replica).schema
    } catch {
      guard case .replicaChanged = error else { throw error }
      let directory = try await lifecycleCall { () async throws(ReplicaLifecycleError) in try await lifecycle.directory() }
      let saved = try await read { try SyncFloorTable.load($0.database) }
      return [saved.schema, directory.minimumSchema].compactMap(\.self).max()
    }
  }

  public func appliedPoints() async throws(SyncError) -> [ReplicaID: StreamPoint] {
    let replica = store.replica
    return try await read { try SyncAppliedTable.points(excluding: replica, in: $0.database) }
  }

  private func performDownload() async throws(SyncError) -> SyncDownloadOutcome {
    guard try await resume() else { return Self.postponedDownload }
    var replica = store.replica
    try await requireClaimed(replica)
    try await refuseNewerSchema(as: replica)
    do {
      try ring.refresh()
    } catch {
      throw .keyRing(error)
    }
    let previous = try await read { try SyncHeldTable.load($0.database) }
    let context = SyncDownloadContext(
      store: store, provider: provider, vault: vault, ring: ring, configuration: configuration, limit: try readerLimit(), wallClock: preferredNow,
      checkpoint: downloadCheckpoint)
    var session = SyncDownloadSession(context: context, previous: previous, unsupported: unsupportedFiles)
    defer { unsupportedFiles = session.unsupported }
    var remints = 0
    var postponed = false
    var (listing, noticeListed) = try await listForeignFiles(excluding: replica)
    while case .collision(let found) = try await session.run(listing, as: replica) {
      guard let next = try await remint(replica, reason: .replicaCollision(found: found), mode: .keepState, count: &remints) else {
        postponed = true
        break
      }
      replica = next
      session.noteRemint()
      (listing, noticeListed) = try await listForeignFiles(excluding: replica)
    }
    let rows = session.retainedRows
    let listed = postponed ? nil : SyncListing.ids(listing)
    let own = replica
    try await write(as: own) { transaction in
      try SyncHeldTable.replace(with: rows, in: transaction.database)
      if let listed { try SyncAppliedTable.prune(keeping: listed, excluding: own, in: transaction.database) }
    }
    if !postponed { _ = try await raisedFloors(as: replica) }
    let moved = postponed ? nil : try await noteMove(listed: noticeListed, as: replica)
    return session.outcome(postponed: postponed, moved: moved)
  }

  /// Read after the listing's files are applied, so a writer they retire is known as retired; a notice that does not open or comes from a retired writer is
  /// ignored and read again on a later call.
  private func noteMove(listed: Bool, as replica: ReplicaID) async throws(SyncError) -> VaultMoveNotice? {
    let (vault, ring) = (vault, ring)
    let saved = try await read { try SyncMoveNoticeTable.load(vault, in: $0.database) }
    if let saved, !saved.ignored, saved.data != nil { return try await read { try SyncMoveNoticeTable.notice(of: vault, keys: { ring.key($0) }, in: $0.database) } }
    guard listed, let data = try? await provider.get(VaultPath.moveNotice), saved.map({ !$0.ignored || $0.data != data }) ?? true else { return nil }
    guard let notice = try? VaultMoveNoticeCodec.open(data, vault: vault, keys: { ring.key($0) }), notice.from != replica, notice.to != replica else { return nil }
    let directory = try await lifecycleCall { () async throws(ReplicaLifecycleError) in try await lifecycle.directory() }
    guard !directory.isRetired(notice.from) else { return nil }
    let millis = millis
    try await write(as: replica) { try SyncMoveNoticeTable.save(data, for: vault, at: millis, in: $0.database) }
    return notice
  }

  private func requireClaimed(_ replica: ReplicaID) async throws(SyncError) {
    try await read { try SyncReplicaGuard.require(replica, in: $0.database) }
  }

  /// Returns false when an interrupted re-mint cannot resume because the device marker cannot be read.
  private func resume() async throws(SyncError) -> Bool {
    switch readiness {
    case .notStarted:
      throw .notStarted
    case .resumeRequired:
      do {
        _ = try await bootstrap()
      } catch {
        guard case .lifecycle(.markerUnavailable) = error else { throw error }
        return false
      }
      return true
    case .started:
      return true
    }
  }

  private func refuseNewerSchema(as replica: ReplicaID) async throws(SyncError) {
    guard let minimum = try await raisedFloors(as: replica).schema, minimum > store.registry.version else { return }
    throw .appUpdateRequired(minimumSchema: minimum, current: store.registry.version)
  }

  /// Written as a change of this replica, so the floor goes out with the upload it precedes.
  private func raiseSchemaFloor(to declared: Int, as replica: ReplicaID) async throws(SyncError) {
    assert(declared <= store.registry.version, "a schema floor of \(declared) would stop this build of registry \(store.registry.version) for good")
    let version = min(declared, store.registry.version)
    let directory = try await lifecycleCall { () async throws(ReplicaLifecycleError) in try await lifecycle.directory() }
    if let floor = directory.minimumSchema, floor >= version { return }
    try await write(as: replica) { transaction in try ReplicaDirectory.read(in: transaction).raiseSchemaFloor(to: version, in: &transaction) }
  }

  private func listForeignFiles(excluding replica: ReplicaID) async throws(SyncError) -> ([ReplicaID: SyncListedReplica], noticeListed: Bool) {
    let objects: [StorageObject]
    do {
      objects = try await provider.listAll(prefix: VaultPath.replicasPrefix)
    } catch {
      throw .storage(error)
    }
    return (SyncListing.group(objects, excluding: replica), objects.contains { $0.key == VaultPath.moveNotice })
  }

  private func readerLimit() throws(SyncError) -> HLCTimestamp {
    let now: Date
    if case .estimate(let trusted) = trustedClock.now() {
      now = trusted
    } else {
      now = store.wallClock()
    }
    let millis = ((now.timeIntervalSince1970 + configuration.futureLimit.timeInterval) * 1_000).rounded(.down)
    let clamped = Int64(min(max(millis, 0), Double(HLCTimestamp.maxWallMillis)))
    guard let limit = HLCTimestamp(wallMillis: clamped, counter: .max, replica: Self.highestReplica) else { throw .corruptState("the reader limit is out of range") }
    return limit
  }

  private func bootstrap() async throws(SyncError) -> ReplicaBootstrap {
    let result: ReplicaBootstrap
    let (policy, configuration) = (provider.capabilities.classPolicy, configuration)
    let leaving: @Sendable (Database) throws -> Void = { db in
      try Self.leaveStorage(db)
      try SyncFloorTable.forgetKey(db)
      try ReplicaAttachTable.clear(db)
    }
    do {
      result = try await lifecycle.bootstrap(admitting: { policy.admits($0, under: configuration) }, leaving: leaving)
    } catch {
      throw SyncError(converting: error)
    }
    readiness = .started
    return result
  }

  /// Forgets what this database knew of the storage it leaves, whose files say nothing of those at the next one. What is kept by vault or by replica stays: a move
  /// notice still counts when the database returns.
  private static let leaveStorage: @Sendable (Database) throws -> Void = { db in
    try SyncOutbox.clear(db)
    try SyncAppliedTable.clear(db)
    try SyncPublishedTable.clear(db)
    try SyncHeldTable.replace(with: [], in: db)
    try SyncCompactionTable.clear(db)
    try SyncAdoptionTable.clear(db)
    try SyncBlobTable.leaveStorage(in: db)
  }

  private func repairDroppedChanges(of replica: ReplicaID) async throws(SyncError) {
    guard let head = try await read({ try ReplicaHistory.head(of: replica, in: $0.database) }) else { return }
    guard let first = try await storeCall({ () async throws(StoreError) in try await store.pendingChanges(limit: 1).first }), first.sequence <= head.last else { return }
    try await dropChanges(through: head.last, of: replica)
  }

  private func dropChanges(through sequence: Int64, of replica: ReplicaID) async throws(SyncError) {
    try await storeCall { () async throws(StoreError) in try await store.dropChanges(through: sequence) { try SyncReplicaGuard.require(replica, in: $0) } }
  }

  /// A saved upload of an earlier id was re-logged by the re-mint that retired that id, so it is dropped rather than put under a prefix this database left.
  private func finishInFlight(as replica: ReplicaID) async throws(SyncError) -> StreamPoint? {
    guard let entry = try await read({ try SyncOutbox.load($0.database) }) else { return nil }
    guard entry.replica == replica else {
      try await write(as: replica) { try SyncOutbox.clear($0.database) }
      return nil
    }
    guard !isHalted else { return nil }
    // At another copy of the vault the stream would have a gap; the re-mint that the self-check asks for there sends the change again.
    if try await attachedReplica() != nil, case .remint(.vaultMoved) = try await selfCheck(of: replica).0 { return nil }
    try await refuseUnstorable(inFlight: entry)
    return try await finish(entry)
  }

  /// A segment sealed while the configuration admitted its classes may resume under one that no longer does, and is then kept, not put.
  private func refuseUnstorable(inFlight entry: SyncOutboxEntry) async throws(SyncError) {
    let count = Int(clamping: entry.last - entry.first + 1)
    let logged = try await storeCall { () async throws(StoreError) in try await store.pendingChanges(limit: count) }
    try refuseUnstorable(try decode(logged.filter { (entry.first...entry.last).contains($0.sequence) }))
  }

  private func finish(_ entry: SyncOutboxEntry) async throws(SyncError) -> StreamPoint {
    let condition: PutCondition = provider.capabilities.supportsPutIfAbsent ? .ifAbsent : .overwrite
    do {
      let receipt = try await provider.put(entry.key, data: entry.data, condition: condition)
      if let serverTime = receipt.serverTime { trustedClock.record(serverDate: serverTime) }
    } catch {
      guard case .alreadyExists = error else { throw .storage(error) }
    }
    try await checkpoint(.putDone)
    let millis = millis
    try await write(as: entry.replica) { transaction in
      try ReplicaHistory.recordSegment(entry.point, first: entry.first, replica: entry.replica, at: millis, in: transaction.database)
      try SyncOutbox.clear(transaction.database)
    }
    try await checkpoint(.recorded)
    try await dropChanges(through: entry.last, of: entry.replica)
    try await checkpoint(.dropped)
    return entry.point
  }

  private func writingKey(floor: KeyID?) async throws(SyncError) -> VaultKey? {
    do {
      try ring.refresh()
    } catch {
      throw .keyRing(error)
    }
    return ring.writingKey(floor: floor)
  }

  /// A rebuild clears the directory's floor records until the vault is joined again, so the engine keeps the highest it has read.
  private func raisedFloors(as replica: ReplicaID) async throws(SyncError) -> SyncFloors {
    let directory = try await lifecycleCall { () async throws(ReplicaLifecycleError) in try await lifecycle.directory() }
    let read = SyncFloors(key: directory.keyFloor, schema: directory.minimumSchema)
    return try await write(as: replica) { try SyncFloorTable.raise(to: read, in: $0.database) }
  }

  private func putManifest(sealedWith key: VaultKey, as replica: ReplicaID) async throws(SyncError) {
    let applied = try await write(as: replica) { transaction in
      try SyncPublishedTable.publishable(
        current: try SyncAppliedTable.points(excluding: replica, in: transaction.database), hasPending: try transaction.hasPendingChanges(), excluding: replica,
        in: transaction.database)
    }
    let manifest = try await lifecycleCall { () async throws(ReplicaLifecycleError) in try await lifecycle.manifest(applied: applied) }
    guard manifest.replica == replica else { throw .replicaChanged }
    let sealed: (key: ObjectKey, data: Data)
    do {
      sealed = try ReplicaManifestCodec.seal(manifest, vault: vault, with: key)
    } catch {
      throw .replicaFile(error)
    }
    do {
      let receipt = try await provider.put(sealed.key, data: sealed.data, condition: .overwrite)
      if let serverTime = receipt.serverTime { trustedClock.record(serverDate: serverTime) }
    } catch {
      throw .storage(error)
    }
  }

  private func selfCheck(of replica: ReplicaID) async throws(SyncError) -> (ReplicaSelfCheckVerdict, [StorageObject]) {
    let listing = try await files(of: replica)
    var attached: (replica: ReplicaID, listing: [ObjectKey])?
    if let earlier = try await attachedReplica() { attached = (earlier, try await (earlier == replica ? listing : files(of: earlier)).map(\.key)) }
    let verdict = try await lifecycleCall { [attached] () async throws(ReplicaLifecycleError) in
      try await lifecycle.selfCheck(listing: listing.map(\.key), attached: attached)
    }
    guard store.replica == replica else { throw .replicaChanged }
    return (verdict, listing)
  }

  private func files(of replica: ReplicaID) async throws(SyncError) -> [StorageObject] {
    do {
      return try await provider.listAll(prefix: VaultPath.replicaPrefix(replica))
    } catch {
      throw .storage(error)
    }
  }

  private func attachedReplica() async throws(SyncError) -> ReplicaID? {
    try await read { try ReplicaAttachTable.attached(in: $0.database) }
  }

  /// Returns nil when the device marker cannot be read; the lifecycle checks it before changing anything.
  private func remint(
    _ replica: ReplicaID, reason: RemintReason, mode: RemintMode, count: inout Int, relaysVault: Bool = false,
    recording move: (origin: ReplicaID, role: SyncMoveRole)? = nil
  ) async throws(SyncError) -> ReplicaID? {
    guard count < Self.maximumRemintsPerUpload else { throw .remintLimitReached(count) }
    count += 1
    try await requireClaimed(replica)
    let also: @Sendable (Database) throws -> Void = { db in
      guard case .moving(let next, let retiring, _, _) = try ReplicaLifecyclePhase.load(db), retiring == replica else { throw SyncError.replicaChanged }
      if let move {
        let held = move.role == .out ? Set(try SyncHeldTable.load(db).keys.map(\.replica)) : []
        try SyncMoveRemintTable.save(origin: move.origin, role: move.role, SyncMoveRemint(retired: retiring, successor: next, partial: held), in: db)
      }
      try SyncCompactionTable.clear(db)
      try SyncAdoptionTable.clear(db)
      try SyncBlobTable.restartReleases(in: db)
      if mode == .rebuild || reason == .vaultMoved {
        try SyncAppliedTable.clear(db)
        try SyncPublishedTable.clear(db)
      }
      if relaysVault {
        // The notice an owner chose to ignore here stays ignored.
        try Self.leaveStorage(db)
        try ReplicaAttachTable.clear(db)
      } else if reason == .vaultMoved {
        try SyncHeldTable.replace(with: [], in: db)
        try SyncMoveNoticeTable.clear(db)
      }
    }
    let (policy, configuration) = (provider.capabilities.classPolicy, configuration)
    do {
      guard relaysVault else { return try await lifecycle.remint(reason: reason, mode: mode, also: also) }
      return try await lifecycle.remintRelayingVault(admitting: { policy.admits($0, under: configuration) }, also: also)
    } catch {
      let current = store.replica
      let phase = try? await read { try ReplicaLifecyclePhase.load($0.database) }
      if phase != .claimed(current) { readiness = .resumeRequired }
      guard case .markerUnavailable = error else { throw SyncError(converting: error) }
      return nil
    }
  }

  /// Re-stamps only a change a rebuild can lower: off against trusted time, and not within tolerance of the public floor a rebuild restarts above.
  private func isClockCorrectionNeeded() async throws(SyncError) -> Bool {
    guard provider.capabilities.reportsServerTime, case .estimate(let trusted) = trustedClock.now() else {
      deviceClock = .unchecked
      return false
    }
    let skew = wallClock().timeIntervalSince(trusted)
    let tolerance = configuration.clockTolerance.timeInterval
    let isWrong = abs(skew) > tolerance
    deviceClock = isWrong ? .wrong(skew: .seconds(skew)) : .correct
    let storeSkew = store.wallClock().timeIntervalSince(trusted)
    guard abs(storeSkew) <= tolerance else { throw .storeClockUntrusted(skew: .seconds(storeSkew)) }
    let floor = try await publicFloor().map { $0.date.timeIntervalSince(trusted) }
    let offsets = try await storeCall { () async throws(StoreError) in try await store.pendingClocks() }.map { $0.date.timeIntervalSince(trusted) }
    return offsets.contains { offset in
      let isOff = offset > configuration.futureLimit.timeInterval || (isWrong && (skew > 0 ? offset > tolerance : offset < -tolerance))
      return isOff && floor.map { offset > $0 + tolerance } ?? true
    }
  }

  private func sendPending(sealedWith key: VaultKey, as replica: ReplicaID) async throws(SyncError) -> [StreamPoint] {
    var points: [StreamPoint] = []
    while !isHalted {
      let pending = try await nextPass()
      guard !pending.isEmpty else { return points }
      try refuseUnstorable(pending)
      for entry in try await sealPass(pending, as: replica, with: key) {
        guard !isHalted else { return points }
        let millis = millis
        try await write(as: replica) { try SyncOutbox.save(entry, at: millis, in: $0.database) }
        try await checkpoint(.outboxSaved)
        points.append(try await finish(entry))
      }
    }
    return points
  }

  private func refuseUnstorable(_ pending: [SyncPendingChange]) throws(SyncError) {
    let policy = provider.capabilities.classPolicy
    for change in pending {
      let syncClass = store.registry[change.record.entity]?.syncClass
      guard policy.admits(syncClass, under: configuration) else { throw .syncClassRefused(kind: change.record.entity, syncClass: syncClass) }
    }
  }

  /// Seals every segment of the pass before the first put, so a change that cannot fit stops the pass with nothing put.
  private func sealPass(_ pending: [SyncPendingChange], as replica: ReplicaID, with key: VaultKey) async throws(SyncError) -> [SyncOutboxEntry] {
    let (head, dependencies) = try await read { transaction in
      (try ReplicaHistory.head(of: replica, in: transaction.database), try SyncAppliedTable.points(excluding: replica, in: transaction.database))
    }
    var previous = head
    let limit = provider.capabilities.maxObjectBytes
    var entries: [SyncOutboxEntry] = []
    var remaining = pending[...]
    while !remaining.isEmpty {
      var count = packedCount(remaining)
      while true {
        let batch = remaining.prefix(count)
        if let sealed = try sealSegment(batch, replica: replica, previous: previous, dependencies: dependencies, key: key), sealed.data.count <= limit {
          let first = batch[batch.startIndex].sequence
          let last = batch[batch.endIndex - 1].sequence
          let entry = SyncOutboxEntry(replica: replica, key: sealed.key, first: first, last: last, tag: sealed.tag, data: sealed.data)
          entries.append(entry)
          previous = entry.point
          remaining = remaining.dropFirst(count)
          break
        }
        guard count > 1 else { throw .changeTooLarge(sequence: batch[batch.startIndex].sequence, limit: limit) }
        count /= 2
      }
    }
    return entries
  }

  private func packedCount(_ pending: ArraySlice<SyncPendingChange>) -> Int {
    let lineLimit = min(max(configuration.maximumSegmentLines, 1), SegmentCodec.maximumLineCount)
    var count = 0
    var bytes = 0
    for change in pending {
      let size = change.line.count + 1
      guard count < lineLimit, count == 0 || bytes + size <= configuration.maximumSegmentBytes else { break }
      count += 1
      bytes += size
    }
    return count
  }

  private func sealSegment(
    _ batch: ArraySlice<SyncPendingChange>, replica: ReplicaID, previous: StreamPoint?, dependencies: [ReplicaID: StreamPoint], key: VaultKey
  ) throws(SyncError) -> SealedFile? {
    guard let first = batch.first?.sequence, let last = batch.last?.sequence, zip(batch, first...).allSatisfy({ $0.sequence == $1 }) else {
      throw .corruptState("the pending changes are not contiguous")
    }
    let schema = batch.map(\.record.schema).max() ?? 0
    guard let header = SegmentHeader(replica: replica, first: first, last: last, previous: previous, dependencies: dependencies, schema: schema) else {
      throw .corruptState("the pending changes do not continue the uploaded stream")
    }
    guard let file = SegmentFile(header: header, lines: batch.map(\.line)) else { throw .corruptState("a pending change is not a segment line") }
    do {
      return try SegmentCodec.seal(file, vault: vault, with: key)
    } catch {
      guard case .payloadTooLarge = error else { throw .codec(error) }
      return nil
    }
  }

  private func nextPass() async throws(SyncError) -> [SyncPendingChange] {
    let budget = max(configuration.uploadPassBytes, 1)
    return try decode(try await storeCall { () async throws(StoreError) in try await store.pendingChanges(limit: Int.max, maximumBytes: budget) })
  }

  private func decode(_ logged: some Collection<LoggedChange>) throws(SyncError) -> [SyncPendingChange] {
    var changes: [SyncPendingChange] = []
    changes.reserveCapacity(logged.count)
    for change in logged {
      guard let json = try? CanonicalJSON.decode(change.line), let record = try? ChangeRecord(json: json) else {
        throw .corruptState("pending change \(change.sequence) is not a change record")
      }
      changes.append(SyncPendingChange(sequence: change.sequence, line: change.line, record: record))
    }
    return changes
  }

  private var millis: Int64 {
    max(0, Int64((preferredNow().timeIntervalSince1970 * 1_000).rounded(.down)))
  }

  /// Upload and compaction times: trusted time when the engine has a sample, the device clock otherwise.
  private var preferredNow: @Sendable () -> Date {
    Self.wallClock(preferring: trustedClock, device: wallClock)
  }

  private func acquire() async {
    while isBusy { await withCheckedContinuation { waiters.append($0) } }
    isBusy = true
  }

  private func release() {
    isBusy = false
    guard !waiters.isEmpty else { return }
    waiters.removeFirst().resume()
  }

  private func read<T: Sendable>(_ body: @Sendable (ReadTransaction) throws -> T) async throws(SyncError) -> T {
    do {
      return try await store.read(body)
    } catch {
      throw SyncError(converting: error)
    }
  }

  private func write<T: Sendable>(as replica: ReplicaID, _ body: @Sendable (inout WriteTransaction) throws -> T) async throws(SyncError) -> T {
    do {
      return try await store.write { transaction in
        try SyncReplicaGuard.require(replica, in: transaction.database)
        return try body(&transaction)
      }
    } catch {
      throw SyncError(converting: error)
    }
  }

  private func storeCall<T>(_ body: () async throws(StoreError) -> T) async throws(SyncError) -> T {
    do {
      return try await body()
    } catch {
      throw SyncError(converting: error)
    }
  }

  private func lifecycleCall<T>(_ body: () async throws(ReplicaLifecycleError) -> T) async throws(SyncError) -> T {
    do {
      return try await body()
    } catch {
      throw SyncError(converting: error)
    }
  }
}

extension Duration {
  fileprivate var timeInterval: TimeInterval {
    Double(components.seconds) + Double(components.attoseconds) / 1e18
  }
}
