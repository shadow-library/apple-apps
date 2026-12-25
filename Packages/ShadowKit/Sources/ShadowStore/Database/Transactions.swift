import Foundation
import GRDB
import ShadowCore

public struct ReadTransaction {
  public let database: Database

  let registry: SchemaRegistry
  let memo: (memos: ReadMemos, generation: UInt64)?

  public init(database: Database, registry: SchemaRegistry) {
    self.init(database: database, registry: registry, memo: nil)
  }

  init(database: Database, registry: SchemaRegistry, memo: (memos: ReadMemos, generation: UInt64)?) {
    self.database = database
    self.registry = registry
    self.memo = memo
  }

  public func state(of ref: EntityRef, scope: StateScope = .vault) throws(StoreError) -> EntityState? {
    try StateLoader(registry: registry).entity(ref, scope: scope, in: database)
  }

  public func states(ofKind kind: EntityKind, scope: StateScope = .vault) throws(StoreError) -> [(ref: EntityRef, state: EntityState)] {
    try StateLoader(registry: registry).entities(ofKind: kind, scope: scope, in: database)
  }

  /// A revisioned entity holds only the revisions its head and marks name; fine for reading the head, never for writing against `revisions`.
  public func stateNamingRevisions(of ref: EntityRef, scope: StateScope = .vault) throws(StoreError) -> EntityState? {
    try StateLoader(registry: registry).entityNamingRevisions(ref, scope: scope, in: database)
  }
}

/// When and by whom writes count as made, for records that several devices make on their own or that come from an older copy: an edit made since then on any
/// device wins over them.
public struct WriteStamp: Sendable {
  public let date: Date
  /// An id of its own for each batch, the same on every device that writes that batch, and never a device's.
  public let replica: ReplicaID

  public init(date: Date, replica: ReplicaID) {
    self.date = date
    self.replica = replica
  }
}

public struct WriteTransaction: ~Copyable {
  /// For the caller's own tables in the same transaction; the kernel's tables must never be written through it.
  public let database: Database
  public private(set) var changes: [ChangeRecord] = []
  private(set) var touched = TouchedRefs()

  let registry: SchemaRegistry
  let clock: HybridLogicalClock
  let ids: UUIDv7Generator
  private var stampClock: HybridLogicalClock?

  init(database: Database, registry: SchemaRegistry, clock: HybridLogicalClock, ids: UUIDv7Generator) {
    self.database = database
    self.registry = registry
    self.clock = clock
    self.ids = ids
  }

  public var nextSequence: Int64 {
    get throws(StoreError) { try StoreError.wrapping { try KernelRow.load(database).nextSequence } }
  }

  public func state(of ref: EntityRef, scope: StateScope = .vault) throws(StoreError) -> EntityState? {
    try StateLoader(registry: registry).entity(ref, scope: scope, in: database)
  }

  public func states(ofKind kind: EntityKind, scope: StateScope = .vault) throws(StoreError) -> [(ref: EntityRef, state: EntityState)] {
    try StateLoader(registry: registry).entities(ofKind: kind, scope: scope, in: database)
  }

  /// Gives every write of `body` the stamp instead of this device's time. The device's clock moves past it, so that its later writes win even when it runs behind.
  public mutating func stamped<Value, Failure: Error>(
    as stamp: WriteStamp, _ body: (inout WriteTransaction) throws(Failure) -> Value
  ) throws(Failure) -> Value {
    let outer = stampClock
    stampClock = HybridLogicalClock(replica: stamp.replica, wallClock: { stamp.date })
    defer { stampClock = outer }
    return try body(&self)
  }

  public mutating func set(_ ref: EntityRef, _ fields: [String: JSONValue]) throws(StoreError) -> ChangeRecord {
    if case .appended = try schema(of: ref).shape { throw .invalidChange("kind \(ref.kind) does not take set") }
    return try commit(record(.set, ref, fields))
  }

  /// `statingSeen` writes down what of the entity was here, so that another device that holds a change this one had not seen learns of that (`RemotePurge`). An older
  /// build keeps such a purge without applying it, so only a product no older build has data of may ask for it.
  public mutating func purge(_ ref: EntityRef, statingSeen: Bool = false) throws(StoreError) -> ChangeRecord {
    _ = try schema(of: ref)
    return try commit(record(.purge, ref, statingSeen ? PurgeSight(try state(of: ref)?.clocks ?? []).fields : [:]))
  }

  public mutating func append(_ ref: EntityRef, item: [String: JSONValue]) throws(StoreError) -> ChangeRecord {
    guard case .appended = try schema(of: ref).shape else { throw .invalidChange("kind \(ref.kind) does not take append") }
    guard try vaultRow("SELECT 1 FROM appended_item WHERE scope = ? AND kind = ? AND key = ?", ref) == nil else {
      throw .invalidChange("\(ref.kind)/\(ref.key) already holds an item")
    }
    return try commit(record(.append, ref, item))
  }

  public mutating func revise(
    _ ref: EntityRef, body: JSONValue, parent: RevisionParent = .head, head: Bool = true, marks: [String] = []
  ) throws(StoreError) -> (record: ChangeRecord, revision: String) {
    try requireRevisioned(ref)
    let parentID: String?
    switch parent {
    case .head:
      let row = try vaultRow("SELECT value FROM field_state WHERE scope = ? AND kind = ? AND key = ? AND slot = ?", ref, [FieldSlot.head.rawValue])
      parentID = try row.flatMap { row throws(StoreError) in try Stored.json(row.stored("value")).stringValue }
    case .none:
      parentID = nil
    case .revision(let id):
      _ = try storedRevision(ref, id)
      parentID = id
    }
    let highest: Int64? = try vaultRow("SELECT MAX(generation) AS highest FROM revision WHERE scope = ? AND kind = ? AND key = ?", ref)?.stored("highest")
    let generation = highest.map { $0 == Int64.max ? $0 : $0 + 1 } ?? 0
    let created = nextClock()
    let item = RevisionItem(parent: parentID, body: body, created: created, generation: generation)
    let record = ChangeRecord.revise(id: ids.next(), clock: created, schema: registry.version, entity: ref.kind, key: ref.key, item: item, head: head, marks: marks)
    return (try commit(record), item.id)
  }

  public mutating func reassert(_ ref: EntityRef, revision: String, head: Bool, marks: [String] = []) throws(StoreError) -> ChangeRecord {
    try requireRevisioned(ref)
    let item = try storedRevision(ref, revision)
    return try commit(.revise(id: ids.next(), clock: nextClock(), schema: registry.version, entity: ref.kind, key: ref.key, item: item, head: head, marks: marks))
  }

  func nextClock() -> HLCTimestamp {
    guard let stampClock else { return clock.now() }
    let stamped = stampClock.now()
    clock.observe(stamped)
    return stamped
  }

  mutating func apply(_ record: ChangeRecord, scope: StateScope = .vault) throws(StoreError) {
    let merge = MergeRoutine(registry: registry)
    var declared = false
    try savepoint {
      declared = try merge.apply(record, scope: scope, in: database)
      try KernelRow.observe(record.clock, ownReplica: clock.replica, in: database)
    }
    if declared { touched.insert(record.ref, scope: scope) }
    clock.observe(record.clock)
  }

  func keepOpaque(_ line: Data, scope: StateScope = .vault) throws(StoreError) {
    let merge = MergeRoutine(registry: registry)
    try savepoint { try merge.keepOpaque(line, scope: scope, in: database) }
  }

  private func schema(of ref: EntityRef) throws(StoreError) -> EntitySchema {
    guard let schema = registry[ref.kind] else { throw .invalidChange("kind \(ref.kind) is not declared") }
    guard try vaultRow("SELECT 1 FROM tombstone WHERE scope = ? AND kind = ? AND key = ?", ref) == nil else { throw .entityPurged(ref) }
    return schema
  }

  private func requireRevisioned(_ ref: EntityRef) throws(StoreError) {
    guard case .revisioned = try schema(of: ref).shape else { throw .invalidChange("kind \(ref.kind) does not take revise") }
  }

  private func storedRevision(_ ref: EntityRef, _ id: String) throws(StoreError) -> RevisionItem {
    guard let row = try vaultRow("SELECT item FROM revision WHERE scope = ? AND kind = ? AND key = ? AND id = ?", ref, [id]) else { throw .unknownRevision(id) }
    return try Stored.revision(row.stored("item"))
  }

  private func vaultRow(_ sql: String, _ ref: EntityRef, _ extra: StatementArguments = []) throws(StoreError) -> Row? {
    try StoreError.wrapping { try database.storeFetchOne(sql, [StateScope.vault.rawValue, ref.kind.rawValue, ref.key.rawValue] + extra) }
  }

  private func record(_ kind: ChangeKind, _ ref: EntityRef, _ fields: [String: JSONValue]) -> ChangeRecord {
    ChangeRecord(id: ids.next(), clock: nextClock(), schema: registry.version, entity: ref.kind, key: ref.key, kind: kind, fields: fields)
  }

  mutating func commit(_ record: ChangeRecord) throws(StoreError) -> ChangeRecord {
    guard record.kind != .set || !record.fields.isEmpty else { throw .invalidChange("a set must carry at least one field") }
    guard registry.isInterpretable(record) else { throw .invalidChange("the \(record.kind.rawValue) on \(record.entity) names a field, mark or value the registry does not admit") }
    let line = record.canonicalBytes()
    guard line.count <= VaultStore.maximumChangeBytes else { throw .changeTooLarge(line.count) }
    let merge = MergeRoutine(registry: registry)
    // A stamped record keeps its clock wherever it goes, as one relayed for another device does.
    let isRelayed = stampClock != nil
    try savepoint {
      for scope in StateScope.allCases { try merge.apply(record, scope: scope, in: database) }
      try database.storeExecute("INSERT INTO change_log (seq, line, relayed) VALUES (?, ?, ?)", [try KernelRow.takeSequence(database), line, isRelayed ? 1 : 0])
    }
    changes.append(record)
    for scope in StateScope.allCases { touched.insert(record.ref, scope: scope) }
    return record
  }

  private func savepoint(_ body: () throws -> Void) throws(StoreError) {
    try StoreError.wrapping {
      try database.inSavepoint {
        try body()
        return .commit
      }
    }
  }
}
