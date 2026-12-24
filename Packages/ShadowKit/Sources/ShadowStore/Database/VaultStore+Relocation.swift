import Foundation
import GRDB
import ShadowCore

extension VaultStore {
  /// Joins the whole vault scope into this replica's own writes, so its bases carry everything; running it again changes nothing.
  public func adoptVaultState(also body: @Sendable (Database) throws -> Void = { _ in }) async throws(StoreError) {
    let registry = registry
    try await writing { db in
      try body(db)
      let state = try StateLoader(registry: registry).state(.vault, in: db)
      let merge = MergeRoutine(registry: registry)
      var touched = TouchedRefs()
      for record in state.records(schema: registry.version) {
        if try merge.apply(record, scope: .own, in: db) { touched.insert(record.ref, scope: .own) }
      }
      for line in state.opaqueLines { try merge.keepOpaque(line, scope: .own, in: db) }
      try self.settlement.prune(touched, in: db)
    }
  }

  /// Relays, as unsent changes kept unchanged through any re-mint, each vault record of a kind `admits` accepts whose clock is above the `frontier` entry of
  /// the replica that stamped it, or that a replica absent from `frontier` stamped, in clock order and leaving state untouched. A record still pending here,
  /// a line without a clock and a kind this registry does not declare are left out.
  public func requeue(
    above frontier: [ReplicaID: HLCTimestamp], admitting admits: @Sendable (EntitySchema) -> Bool, also body: @Sendable (Database) throws -> Void = { _ in }
  ) async throws(StoreError) -> Int {
    let registry = registry
    return try await writing { db in
      try body(db)
      let state = try StateLoader(registry: registry).state(.vault, in: db)
      let relayed = PendingChange.relayed(from: state, registry: registry, besides: try PendingChange.all(in: db)) { record in
        guard let schema = registry[record.entity], admits(schema) else { return false }
        return frontier[record.clock.replica].map { record.clock > $0 } ?? true
      }
      for change in relayed { try change.insert(at: try KernelRow.takeSequence(db), in: db) }
      return relayed.count
    }
  }

  /// Continues as `newReplica` in a vault that holds none of this store's changes, in one transaction: every record `isForgotten` names goes, unsent ones too,
  /// and every other vault record of a class `admits` accepts is relayed as `requeue(above:admitting:also:)` does, ahead of the changes still pending. The own
  /// writes then hold all that is pending, so a later base carries it too. A nil class stands for what this registry does not declare: a kind, which is relayed
  /// like any other, or a line without a clock, which only the own writes can carry.
  public func remintRelayingVault(
    to newReplica: ReplicaID, forgetting isForgotten: @Sendable (EntityRef) -> Bool, admitting admits: @Sendable (SyncClass?) -> Bool,
    also body: @Sendable (Database) throws -> Void = { _ in }
  ) async throws(StoreError) {
    let registry = registry
    try await remint(
      to: newReplica, mode: .keepState,
      logging: { db in
        let state = try StateLoader(registry: registry).state(.vault, in: db)
        try self.drop(Set(state.refs + state.foreign.map(\.ref)).filter(isForgotten), in: db)
        let pending = try PendingChange.all(in: db).filter { !isForgotten($0.record.ref) }
        let relayed = PendingChange.relayed(from: state, registry: registry, besides: pending) { !isForgotten($0.ref) && admits(registry[$0.entity]?.syncClass) }
        return relayed + pending
      },
      also: { db in
        if admits(nil) {
          try db.storeExecute(
            "INSERT OR IGNORE INTO opaque_line (scope, bytes) SELECT ?, bytes FROM opaque_line WHERE scope = ?", [StateScope.own.rawValue, StateScope.vault.rawValue])
        }
        try body(db)
      })
  }

  private func drop(_ refs: Set<EntityRef>, in db: Database) throws {
    guard !refs.isEmpty else { return }
    var touched = TouchedRefs()
    for ref in refs {
      for table in KernelSchema.entityTables { try db.storeExecute("DELETE FROM \(table) WHERE kind = ? AND key = ?", [ref.kind.rawValue, ref.key.rawValue]) }
      touched.insert(ref, scope: .vault)
    }
    _ = try settlement.reconcile(touched, origin: .remote, in: db)
  }
}

/// A line of the change log; a relayed one carries another write's record unchanged.
struct PendingChange: Sendable {
  let record: ChangeRecord
  let isRelayed: Bool

  static func all(in db: Database) throws -> [PendingChange] {
    try db.storeFetchAll("SELECT line, relayed FROM change_log ORDER BY seq", []).map { row in
      PendingChange(record: try Stored.record(row.stored("line")), isRelayed: (try row.stored("relayed") as Int64) == 1)
    }
  }

  /// The state's records in clock order, but for those `pending` holds already.
  static func relayed(from state: VaultState, registry: SchemaRegistry, besides pending: [PendingChange], where isWanted: (ChangeRecord) -> Bool) -> [PendingChange] {
    let clocks = Set(pending.map(\.record.clock))
    return state.records(schema: registry.version).filter { !clocks.contains($0.clock) && isWanted($0) }.sorted { $0.clock < $1.clock }.map {
      PendingChange(record: $0, isRelayed: true)
    }
  }

  func insert(at sequence: Int64, in db: Database) throws {
    try db.storeExecute("INSERT INTO change_log (seq, line, relayed) VALUES (?, ?, ?)", [sequence, record.canonicalBytes(), isRelayed ? 1 : 0])
  }
}
