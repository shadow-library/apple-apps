import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Keeps the index equal to the merged records, inside the same transaction as every write and every sync. A record it cannot read is left out of the index and
/// kept in the store, so one bad record from another device never stops a sync.
public struct FolioReconciler: StoreReconciler {
  /// Raised when what a table holds changes meaning; a changed definition is noticed by itself.
  static let revision = 1

  static let migrationPrefix = FolioCore.identifier + ".index."
  private static let layoutTable = IndexTable.prefix + "layout"
  private static let definitions =
    FolioKind.allCases.map(IndexTable.definition(of:)) + [LinkTable.definition, TextTable.definition, FaultTable.definition, RemovedTable.definition]

  public let registry: SchemaRegistry
  private let fingerprint: String

  public init(registry: SchemaRegistry = FolioSchema.registry) {
    self.registry = registry
    let parts = ["\(Self.revision)", String(decoding: registry.canonicalDescription(), as: UTF8.self)] + Self.definitions
    fingerprint = sha256Hex(parts.map { "\($0.utf8.count):\($0)" }.joined())
  }

  /// Builds the index when the store is opened with a layout it does not have yet.
  public var migrations: [StoreMigration] {
    let reconciler = self
    let identifier = Self.migrationPrefix + fingerprint
    return [
      StoreMigration(identifier: identifier) { database in
        if try reconciler.layOut(in: database) { try reconciler.project(in: database) }
        // GRDB runs an identifier once; forgetting the other layouts lets one that comes back (an older build reopening the file) lay out again.
        try database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier LIKE ? AND identifier <> ?", arguments: [Self.migrationPrefix + "%", identifier])
      }
    ]
  }

  public func reconcile(_ touched: [EntityRef], origin: ChangeOrigin, in database: Database) throws {
    try reconcile(touched, origin: origin, purges: [:], in: database)
  }

  public func reconcile(_ touched: [EntityRef], purges: [EntityRef: RemotePurge], in database: Database) throws {
    try reconcile(touched, origin: .remote, purges: purges, in: database)
    try LostPages.note(purges, in: ReadTransaction(database: database, registry: registry))
  }

  private func reconcile(_ touched: [EntityRef], origin: ChangeOrigin, purges: [EntityRef: RemotePurge], in database: Database) throws {
    if try layOut(in: database) { return try project(in: database) }
    let transaction = ReadTransaction(database: database, registry: registry)
    for ref in touched {
      guard let kind = FolioKind(ref.kind) else { continue }
      let state = try transaction.state(of: ref)
      let before = origin == .remote && kind == .block ? try IndexReads(transaction).record(BlockRecord.self, ref) : nil
      try index(ref, of: kind, state, in: database)
      // What replaced a text can have been deleted right after, in the same batch.
      if origin == .remote, kind == .block { try LostTextTable.note(before, replacedBy: purges[ref]?.before ?? state, of: ref, in: transaction) }
    }
  }

  public func reset(in database: Database) throws {
    try layOut(in: database)
    try clear(in: database)
  }

  func rebuild(in database: Database) throws {
    try layOut(in: database)
    try clear(in: database)
    try project(in: database)
  }

  private func project(in database: Database) throws {
    let transaction = ReadTransaction(database: database, registry: registry)
    for kind in FolioKind.allCases {
      for (ref, state) in try transaction.states(ofKind: kind.entityKind) { try index(ref, of: kind, state, in: database) }
    }
  }

  private func clear(in database: Database) throws {
    for table in FolioKind.allCases.map(IndexTable.name(of:)) + [LinkTable.name, TextTable.name, FaultTable.name, RemovedTable.name] {
      try database.execute(sql: "DELETE FROM \(table)")
    }
  }

  @discardableResult
  private func layOut(in database: Database) throws -> Bool {
    try database.execute(sql: "CREATE TABLE IF NOT EXISTS \(Self.layoutTable) (slot INTEGER PRIMARY KEY CHECK (slot = 1), fingerprint TEXT NOT NULL) STRICT")
    guard try String.fetchOne(database, sql: "SELECT fingerprint FROM \(Self.layoutTable)") != fingerprint else { return false }
    let tables = try String.fetchAll(
      database, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name GLOB ? AND name <> ? AND name NOT GLOB ?",
      arguments: [IndexTable.prefix + "*", Self.layoutTable, TextTable.search + "_*"])
    for table in tables.sorted(by: { first, _ in first == TextTable.search }) { try database.execute(sql: "DROP TABLE IF EXISTS \(table)") }
    for definition in Self.definitions { try database.execute(sql: definition) }
    try database.execute(sql: "INSERT OR REPLACE INTO \(Self.layoutTable) (slot, fingerprint) VALUES (1, ?)", arguments: [fingerprint])
    return true
  }

  private func index(_ ref: EntityRef, of kind: FolioKind, _ state: EntityState?, in database: Database) throws {
    switch kind {
    case .page:
      let page = try replace(PageRecord.self, ref, state, in: database)
      try TextTable.replace(page?.title, of: .title, from: ref.key.rawValue, on: page?.id, in: database)
      try TextTable.replace(page?.summary, of: .summary, from: ref.key.rawValue, on: page?.id, in: database)
    case .block:
      let block = try replace(BlockRecord.self, ref, state, in: database)
      try LinkTable.replace(block.map(LinkTable.links(of:)) ?? [], from: ref.key.rawValue, on: block?.place.page, in: database)
      try TextTable.replace(block.map(TextTable.words(of:)), of: .block, from: ref.key.rawValue, on: block?.place.page, in: database)
    case .cell:
      let cell = try replace(CellRecord.self, ref, state, in: database)
      try LinkTable.replace(cell.map(LinkTable.links(of:)) ?? [], from: ref.key.rawValue, on: cell?.row, in: database)
      try TextTable.replace(cell.map(TextTable.words(of:)), of: .cell, from: ref.key.rawValue, on: cell?.row, in: database)
    case .tag: _ = try replace(TagRecord.self, ref, state, in: database)
    case .pageTag: _ = try replace(PageTagRecord.self, ref, state, in: database)
    case .property: _ = try replace(PropertyRecord.self, ref, state, in: database)
    case .option: _ = try replace(OptionRecord.self, ref, state, in: database)
    case .view: _ = try replace(ViewRecord.self, ref, state, in: database)
    case .template: _ = try replace(TemplateRecord.self, ref, state, in: database)
    case .version: _ = try replace(VersionRecord.self, ref, state, in: database)
    case .conflict: _ = try replace(ConflictRecord.self, ref, state, in: database)
    case .settings: _ = try replace(SettingsRecord.self, ref, state, in: database)
    }
  }

  /// The live record, after its row was written, or deleted when there is none.
  private func replace<Record: IndexedRecord>(_: Record.Type, _ ref: EntityRef, _ state: EntityState?, in database: Database) throws -> Record? {
    let table = IndexTable.name(of: Record.kind)
    let reading = Record.reading(state, of: ref)
    if case .unreadable(let fault) = reading { try FaultTable.replace(fault, of: ref, in: database) } else { try FaultTable.replace(nil, of: ref, in: database) }
    if FolioSchemaRules.isRemovable(Record.kind) { try RemovedTable.replace(reading.entry.flatMap { $0.isRemoved ? $0.record.indexOwner : nil }, of: ref, in: database) }
    guard let record = reading.live else {
      try database.execute(sql: "DELETE FROM \(table) WHERE key = ?", arguments: [ref.key.rawValue])
      return nil
    }
    let members = JSONValue.object(record.members.values.merging(record.identityMembers) { $1 })
    try database.execute(
      sql: """
        INSERT INTO \(table) (key, owner, parent, rank, members) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT (key) DO UPDATE SET owner = excluded.owner, parent = excluded.parent, rank = excluded.rank, members = excluded.members
        """,
      arguments: [ref.key.rawValue, record.indexOwner, record.indexParent, record.indexRank, String(decoding: CanonicalJSON.encode(members), as: UTF8.self)])
    return record
  }
}
