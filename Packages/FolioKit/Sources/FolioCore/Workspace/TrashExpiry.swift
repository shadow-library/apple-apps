import GRDB
import ShadowCore
import ShadowStore

/// What says how late it is when something is deleted for good because its time is over.
public enum ExpiryClock: Sendable {
  /// Only this device's clock, which can be wrong for a while. What it finds too old goes once it was found so on an earlier day as well.
  case device
  /// A server's time.
  case trusted
}

/// Decides what goes of the things found too old to keep, and remembers on this device since when it has found the others so.
struct TrashExpiry {
  /// Less than a day, so that what is found one morning can go the next.
  static let wait: Int64 = 20 * 3_600_000

  let kind: FolioKind
  let clock: ExpiryClock

  /// `keys` are all of the kind that are too old now. One that is not among them any more loses its note, so that a clock that ran ahead for an hour counts for nothing.
  func ripe(_ keys: [String], in workspace: FolioWorkspace) async throws(FolioError) -> Set<String> {
    let kind = kind.rawValue
    let notes = try await workspace.read { reads in try reads.run { database in try ExpiryTable.load(kind, in: database) } }
    let now = workspace.moment().millis
    // A time still to come is from before the device's clock was set right.
    let kept = clock == .trusted ? [:] : notes.filter { keys.contains($0.key) && $0.value <= now }
    let added = clock == .trusted ? [] : keys.filter { kept[$0] == nil }
    if !added.isEmpty || kept.count < notes.count {
      try await workspace.write { _, transaction in
        try ExpiryTable.replace(kept.merging(added.map { ($0, now) }) { $1 }, of: kind, in: transaction.database)
      }
    }
    return clock == .trusted ? Set(keys) : Set(kept.filter { now - $0.value >= Self.wait }.keys)
  }
}

/// When this device first found each thing too old to keep.
private enum ExpiryTable {
  static let name = "fo_local_expiry"

  static func load(_ kind: String, in database: Database) throws -> [String: Int64] {
    guard try database.tableExists(name) else { return [:] }
    return try Row.fetchAll(database, sql: "SELECT key, seen_at FROM \(name) WHERE kind = ?", arguments: [kind]).reduce(into: [:]) { $0[$1["key"]] = $1["seen_at"] }
  }

  static func replace(_ notes: [String: Int64], of kind: String, in database: Database) throws {
    try database.execute(sql: "CREATE TABLE IF NOT EXISTS \(name) (kind TEXT NOT NULL, key TEXT NOT NULL, seen_at INTEGER NOT NULL, PRIMARY KEY (kind, key)) STRICT, WITHOUT ROWID")
    try database.execute(sql: "DELETE FROM \(name) WHERE kind = ?", arguments: [kind])
    for (key, seen) in notes { try database.execute(sql: "INSERT INTO \(name) (kind, key, seen_at) VALUES (?, ?, ?)", arguments: [kind, key, seen]) }
  }
}

extension IndexReads {
  /// How many days the trash is kept; nil when nothing in it is deleted by itself, because the owner empties it by hand or this build cannot read what they chose.
  func trashDays() throws(FolioError) -> Int? {
    let settings = try record(SettingsRecord.self, FolioKey.settings.ref)
    if settings == nil, try run({ database in try FaultTable.holds(FolioKey.settings.ref, in: database) }) { return nil }
    let days = (settings ?? SettingsRecord()).trashDays
    return days > 0 ? days : nil
  }

  /// When each page in the trash is deleted for good; one that is kept has no time.
  func expiries(of trashed: [PageStub]) throws(FolioError) -> [PageID: Int64] {
    guard let days = try trashDays() else { return [:] }
    let transaction = ReadTransaction(database: database, registry: FolioSchema.registry)
    var expiries = [PageID: Int64]()
    for page in trashed {
      let written = try run { _ in try transaction.state(of: page.id.ref) }.flatMap { state -> Int64? in
        guard case .record(let record) = state else { return nil }
        return record[field: PageField.trashed.rawValue]?.clock.wallMillis
      }
      expiries[page.id] = TrashList.expiry(of: page, writtenAt: written, days: days)
    }
    return expiries
  }
}
