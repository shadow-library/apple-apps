import Foundation
import GRDB
import OSLog
import ShadowCore
import Synchronization

public final class VaultStore: Sendable {
  public static let maximumChangeBytes = 4 * 1024 * 1024
  static let logger = Logger(category: "store")

  public let registry: SchemaRegistry
  let storedRegistryVersion: Int

  let settlement: Settlement
  let directory: URL?
  let databaseName: String?
  private let files: any VaultFiles
  private let backup: StoreBackupPolicy

  private let writer: any DatabaseWriter
  public let wallClock: @Sendable () -> Date
  private let ids: UUIDv7Generator
  private let clock: Mutex<HybridLogicalClock?>
  private let currentReplica: Mutex<ReplicaID>
  private let memos: ReadMemos

  private init(
    writer: any DatabaseWriter, settlement: Settlement, row: KernelRow, directory: URL?, databaseName: String?, files: any VaultFiles, backup: StoreBackupPolicy,
    wallClock: @escaping @Sendable () -> Date, memos: ReadMemos
  ) {
    self.writer = writer
    self.memos = memos
    self.directory = directory
    self.databaseName = databaseName
    self.files = files
    self.backup = backup
    self.settlement = settlement
    registry = settlement.registry
    storedRegistryVersion = row.registryVersion
    self.wallClock = wallClock
    ids = UUIDv7Generator(wallClock: wallClock)
    clock = Mutex(nil)
    currentReplica = Mutex(row.replica)
  }

  public var replica: ReplicaID {
    currentReplica.withLock { $0 }
  }

  /// Beside the database, so the directory's backup policy and file protection cover it; nil for an in-memory store.
  public var blobDirectory: URL? {
    guard let directory, let databaseName else { return nil }
    return directory.appending(path: Self.blobFolderName(databaseName), directoryHint: .isDirectory)
  }

  static func blobFolderName(_ databaseName: String) -> String {
    databaseName + "-blobs"
  }

  /// The database's directory belongs to the vault; see ``setExcludedFromBackup(_:)``. A registry declaring a kind outside `admittedClasses` is refused.
  public static func open(
    _ location: StoreLocation, registry: SchemaRegistry, migrations: [StoreMigration] = [], wallClock: @escaping @Sendable () -> Date = { Date() },
    reconciler: (any StoreReconciler)? = nil, backup: StoreBackupPolicy = .adjustable, admittedClasses: Set<SyncClass> = Set(SyncClass.allCases)
  ) throws(StoreError) -> VaultStore {
    try open(
      location, registry: registry, migrations: migrations, wallClock: wallClock, reconciler: reconciler, backup: backup, admittedClasses: admittedClasses,
      files: SystemVaultFiles())
  }

  static func open(
    _ location: StoreLocation, registry: SchemaRegistry, migrations: [StoreMigration], wallClock: @escaping @Sendable () -> Date, reconciler: (any StoreReconciler)?,
    backup: StoreBackupPolicy = .adjustable, admittedClasses: Set<SyncClass> = Set(SyncClass.allCases), files: any VaultFiles
  ) throws(StoreError) -> VaultStore {
    if let refused = registry.schemas.first(where: { !admittedClasses.contains($0.syncClass) }) {
      throw .syncClassNotAdmitted(kind: refused.kind, syncClass: refused.syncClass)
    }
    let migrator = try KernelSchema.migrator(migrations)
    let settlement = Settlement(registry: registry, reconciler: reconciler)
    return try StoreError.wrapping {
      var configuration = Configuration()
      configuration.label = "ShadowStore"
      configuration.busyMode = .timeout(5)
      let writer: any DatabaseWriter
      let directory: URL?
      let databaseName: String?
      let protection = VaultFileProtection(files: files)
      switch location {
      case .file(let url):
        directory = url.deletingLastPathComponent()
        databaseName = url.lastPathComponent
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try protection.prepare(directory: url.deletingLastPathComponent())
        if backup == .alwaysExcluded {
          try VaultBackupExclusion(files: files, directory: url.deletingLastPathComponent(), databaseName: url.lastPathComponent).apply(true)
        }
        writer = try DatabasePool(path: url.path(percentEncoded: false), configuration: configuration)
      case .inMemory:
        directory = nil
        databaseName = nil
        writer = try DatabaseQueue(configuration: configuration)
      }
      try migrator.migrate(writer)
      if case .file(let url) = location { try protection.seal(database: url) }
      let row = try writer.write { db in
        let row = try KernelRow.prepare(db, registry: registry) { ReplicaID(UUID.v7(at: wallClock())) }
        let storedRegistry = try row.storedRegistry()
        guard row.registryVersion < registry.version else {
          guard row.registry == registry.canonicalDescription() else {
            throw StoreError.incompatibleRegistry("the registry changed without a version bump: version \(registry.version) is stored with a different description")
          }
          return row
        }
        _ = try settlement.reconcile(try RegistryUpgrade(registry: registry).run(from: storedRegistry, in: db), origin: .upgrade, in: db)
        try KernelRow.saveRegistry(registry, in: db)
        return row
      }
      let memos = ReadMemos()
      try writer.writeWithoutTransaction { db in db.add(transactionObserver: memos, extent: .observerLifetime) }
      return VaultStore(
        writer: writer, settlement: settlement, row: row, directory: directory, databaseName: databaseName, files: files, backup: backup, wallClock: wallClock,
        memos: memos)
    }
  }

  /// Closes the database for good, as before its files are deleted: a read or write in flight finishes first and every later one fails. It throws when
  /// the writer connection refuses to close (a statement still open on it), which leaves the store usable, or when a reader refuses, which leaves it
  /// closed all the same.
  public func close() throws(StoreError) {
    try StoreError.wrapping { try writer.close() }
  }

  /// The flag is guidance to the system, not a guarantee, and `true` is refused while the directory holds files the vault does not own.
  /// An in-memory store ignores it; a store opened with ``StoreBackupPolicy/alwaysExcluded`` refuses `false`.
  public func setExcludedFromBackup(_ excluded: Bool) throws(StoreError) {
    if !excluded, backup == .alwaysExcluded { throw .backupExclusionPinned }
    guard let directory, let databaseName else { return }
    try VaultBackupExclusion(files: files, directory: directory, databaseName: databaseName).apply(excluded)
  }

  public func read<T: Sendable>(_ body: @Sendable (ReadTransaction) throws -> T) async throws(StoreError) -> T {
    try await readingTransaction(body)
  }

  public func write<T: Sendable>(_ body: @Sendable (inout WriteTransaction) throws -> T) async throws(StoreError) -> T {
    try await writing { db in try self.transacting(in: db, body) }
  }

  func transacting<T>(in db: Database, _ body: (inout WriteTransaction) throws -> T) throws -> T {
    let row = try KernelRow.load(db)
    var transaction = WriteTransaction(database: db, registry: registry, clock: clock(for: row), ids: ids)
    let result = try body(&transaction)
    _ = try settlement.settle(transaction.touched, origin: .local, in: db)
    if let latest = transaction.clock.latest, latest != row.clock { try KernelRow.saveClock(latest, in: db) }
    return result
  }

  public func loadState(_ scope: StateScope) async throws(StoreError) -> VaultState {
    let loader = StateLoader(registry: registry)
    return try await reading { db in try loader.state(scope, in: db) }
  }

  public func pendingChanges(limit: Int) async throws(StoreError) -> [LoggedChange] {
    try await reading { db in
      try db.storeFetchAll("SELECT seq, line FROM change_log ORDER BY seq LIMIT ?", [max(limit, 0)]).map { row throws(StoreError) in
        LoggedChange(sequence: try row.stored("seq"), line: try row.stored("line"))
      }
    }
  }

  public func pendingChanges(limit: Int, maximumBytes: Int) async throws(StoreError) -> [LoggedChange] {
    try await reading { db in
      guard limit > 0 else { return [] }
      var changes = [LoggedChange]()
      var total = 0
      let rows = try db.storeFetchCursor("SELECT seq, line FROM change_log ORDER BY seq LIMIT ?", [limit])
      while let row = try rows.next() {
        let change = LoggedChange(sequence: try row.stored("seq"), line: try row.stored("line"))
        if !changes.isEmpty, total + change.line.count > maximumBytes { break }
        total += change.line.count
        changes.append(change)
      }
      return changes
    }
  }

  public func pendingClocks() async throws(StoreError) -> [HLCTimestamp] {
    try await reading { db in
      var clocks = [HLCTimestamp]()
      let rows = try db.storeFetchCursor("SELECT line FROM change_log WHERE relayed = 0 ORDER BY seq", [])
      while let row = try rows.next() { clocks.append(try Stored.record(row.stored("line")).clock) }
      return clocks
    }
  }

  /// `also` runs in the drop's transaction, so a change it refuses is neither dropped nor acknowledged.
  public func dropChanges(through sequence: Int64, also body: @Sendable (Database) throws -> Void = { _ in }) async throws(StoreError) {
    try await writing { db in
      try body(db)
      let dropped = try db.storeFetchAll("SELECT line FROM change_log WHERE seq <= ?", [sequence]).map { row throws(StoreError) in try Stored.record(row.stored("line")).clock }
      try db.storeExecute("DELETE FROM change_log WHERE seq <= ?", [sequence])
      if let highest = dropped.max() { try KernelRow.acknowledge(highest, in: db) }
    }
  }

  public func remint(to newReplica: ReplicaID, mode: RemintMode, also body: @Sendable (Database) throws -> Void = { _ in }) async throws(StoreError) {
    try await remint(to: newReplica, mode: mode, logging: { db in try PendingChange.all(in: db) }, also: body)
  }

  /// `logging` runs first in the transaction and returns the whole change log the new replica starts with.
  func remint(
    to newReplica: ReplicaID, mode: RemintMode, logging log: @Sendable (Database) throws -> [PendingChange], also body: @Sendable (Database) throws -> Void
  ) async throws(StoreError) {
    try await writing { db in
      var row = try KernelRow.load(db)
      guard row.replica != newReplica else { throw StoreError.replicaReused(newReplica) }
      let pending = try log(db)
      let merge = MergeRoutine(registry: self.registry)
      let relogged: [PendingChange]
      let scopes: [StateScope]
      var touched = TouchedRefs()
      switch mode {
      case .keepState:
        scopes = [.own]
        try KernelSchema.clear(.own, in: db)
        relogged = pending
      case .rebuild:
        scopes = StateScope.allCases
        for scope in scopes { try KernelSchema.clear(scope, in: db) }
        let clock = HybridLogicalClock(replica: newReplica, wallClock: self.wallClock, latest: row.rebuildFloor)
        relogged = pending.map { change in
          guard !change.isRelayed else { return change }
          let record = change.record
          return PendingChange(
            record: ChangeRecord(
              id: self.ids.next(), clock: clock.now(), schema: record.schema, entity: record.entity, key: record.key, kind: record.kind, fields: record.fields),
            isRelayed: false)
        }
        row.clock = clock.latest
      }
      for change in relogged {
        for scope in scopes {
          if try merge.apply(change.record, scope: scope, in: db) { touched.insert(change.record.ref, scope: scope) }
        }
      }
      try db.execute(sql: "DELETE FROM change_log")
      for (index, change) in relogged.enumerated() { try change.insert(at: Int64(index) + 1, in: db) }
      row.replica = newReplica
      row.nextSequence = Int64(relogged.count) + 1
      try row.saveIdentity(db)
      try self.settlement.prune(touched, in: db)
      if mode == .rebuild {
        try self.settlement.reset(in: db)
        _ = try self.settlement.reconcile(touched, origin: .local, in: db)
      }
      try body(db)
    }
    currentReplica.withLock { $0 = newReplica }
  }

  public func publicClockFloor() async throws(StoreError) -> HLCTimestamp? {
    try await reading { db in try KernelRow.load(db).rebuildFloor }
  }

  func addCommitObserver(_ observer: any TransactionObserver & Sendable) async throws {
    try await writer.writeWithoutTransaction { database in database.add(transactionObserver: observer, extent: .observerLifetime) }
  }

  func removeCommitObserver(_ observer: any TransactionObserver & Sendable) {
    writer.asyncWriteWithoutTransaction { database in database.remove(transactionObserver: observer) }
  }

  func observe(_ remote: HLCTimestamp) {
    clock.withLock { $0 }?.observe(remote)
  }

  private func clock(for row: KernelRow) -> HybridLogicalClock {
    let clock = clock.withLock { cached in
      if let cached, cached.replica == row.replica { return cached }
      let fresh = HybridLogicalClock(replica: row.replica, wallClock: wallClock, latest: row.clock)
      cached = fresh
      return fresh
    }
    for floor in [row.clock, row.observed].compactMap(\.self) { clock.observe(floor) }
    return clock
  }

  func reading<T: Sendable>(_ body: @Sendable (Database) throws -> T) async throws(StoreError) -> T {
    do {
      return try await writer.read(body)
    } catch {
      throw StoreError(converting: error)
    }
  }

  /// The generation is read before the snapshot is taken and again after, so a transaction whose state belongs to one generation carries it.
  func readingTransaction<T: Sendable>(_ body: @Sendable (ReadTransaction) throws -> T) async throws(StoreError) -> T {
    let registry = registry
    let memos = memos
    let generation = memos.current
    return try await reading { db in
      try db.storeExecute("SELECT 1 FROM kernel_state LIMIT 1", [])
      let pinned = generation.isMultiple(of: 2) && memos.current == generation
      return try body(ReadTransaction(database: db, registry: registry, memo: pinned ? (memos, generation) : nil))
    }
  }

  func writing<T: Sendable>(_ body: @Sendable (Database) throws -> T) async throws(StoreError) -> T {
    do {
      return try await writer.writeWithoutTransaction { database in try Self.committing(database, body) }
    } catch {
      throw StoreError(converting: error)
    }
  }

  /// Blocks until the writer is free, so it is called only from inside another store's write, never from a task.
  func writingNested<T>(_ body: (Database) throws -> T) throws -> T {
    try writer.writeWithoutTransaction { database in try Self.committing(database, body) }
  }

  private static func committing<T>(_ database: Database, _ body: (Database) throws -> T) throws -> T {
    try leaveStrandedReadOnlyMode(database)
    var result: T?
    try database.inTransaction {
      result = try body(database)
      return .commit
    }
    guard let result else { preconditionFailure("a committed transaction ran its body") }
    return result
  }

  /// Under load a cancelled access has been seen to leave the connection in `PRAGMA query_only` with no read-only access open, so the next write's
  /// `BEGIN IMMEDIATE` failed with SQLITE_READONLY; between accesses the connection is never meant to be read-only.
  private static func leaveStrandedReadOnlyMode(_ database: Database) throws {
    guard try Bool.fetchOne(database, sql: "PRAGMA query_only") == true else { return }
    logger.notice("A write found the connection left read-only and made it writable again")
    try database.execute(sql: "PRAGMA query_only = 0")
  }
}
