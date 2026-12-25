import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Records another device deleted for good without having seen what was done to their page here, as they were until then, for `PageRecovery` to make anew: a deleted
/// id is spent, and nothing can be written from inside a sync. Local to the device.
enum LostRecordTable {
  static let name = "fo_local_lost_record"

  /// `page` is where a record belongs. Beside the kinds of records, `gone` stands for a page that is not here any more while something of it still is.
  private static let definition = """
    CREATE TABLE IF NOT EXISTS \(name) (
      kind TEXT NOT NULL, key TEXT NOT NULL, page TEXT NOT NULL, members TEXT NOT NULL, state TEXT NOT NULL, PRIMARY KEY (kind, key)
    ) STRICT, WITHOUT ROWID
    """

  static let gone = "gone"

  enum State: String {
    /// To be made anew.
    case lost
    /// Made anew, and kept until all the others are, which may name it.
    case recovered
    /// The deletion of its page is still to come, and only with that is it known whether the page is lost.
    case waiting
    /// The same for one with a change the deleting device had not seen,
    case edited
    /// after which the owner threw the page away.
    case discarded
    /// A page that is still here and was in the trash only because it was inside of one that is gone.
    case thrownAway
  }

  struct Noted {
    let key: String
    let page: PageID
    let members: String

    func record<Record: IndexedRecord>(_: Record.Type) -> Record? { IndexReads.decode(Record.self, key: key, members: members) }

    var removed: JSONValue? { (try? CanonicalJSON.decode(Data(members.utf8), mode: .lenient))?[CommonField.removed.rawValue] }
  }

  /// `removed` is what the store says of a record that was removed: its page comes back as it was, not with everything ever taken from it.
  static func put(_ record: some RecoverableRecord, removed: JSONValue? = nil, on page: PageID, _ state: State, in database: Database) throws {
    var members = record.members.values.merging(record.identityMembers) { $1 }
    members[CommonField.removed.rawValue] = removed
    try put(type(of: record).kind.rawValue, record.ref.key.rawValue, on: page, .object(members), state, in: database)
  }

  static func putGone(_ page: PageID, in database: Database) throws { try put(gone, page.text, on: page, .object([:]), .lost, in: database) }

  private static func put(_ kind: String, _ key: String, on page: PageID, _ members: JSONValue, _ state: State, in database: Database) throws {
    try database.execute(sql: definition)
    try database.execute(
      sql: "INSERT OR REPLACE INTO \(name) (kind, key, page, members, state) VALUES (?, ?, ?, ?, ?)",
      arguments: [kind, key, page.text, String(decoding: CanonicalJSON.encode(members), as: UTF8.self), state.rawValue])
  }

  /// Settles what waited for the deletion of its page.
  static func settle(_ page: PageID, isLost: Bool, in database: Database) throws {
    guard try database.tableExists(name) else { return }
    let sql = isLost ? "UPDATE \(name) SET state = '\(State.lost.rawValue)'" : "DELETE FROM \(name)"
    try database.execute(sql: "\(sql) WHERE page = ? AND \(isWaiting)", arguments: [page.text])
  }

  private static let isWaiting = "state IN (\([State.waiting, .edited, .discarded].map { "'\($0.rawValue)'" }.joined(separator: ", ")))"

  static func has(_ state: State, on page: PageID, in database: Database) throws -> Bool { try has("page = ? AND state = ?", [page.text, state.rawValue], in: database) }

  static func has(_ state: State, _ ref: EntityRef, in database: Database) throws -> Bool {
    try has("kind = ? AND key = ? AND state = ?", [ref.kind.rawValue, ref.key.rawValue, state.rawValue], in: database)
  }

  /// Whether a record is to come back, or has.
  static func holds(_ ref: EntityRef, in database: Database) throws -> Bool {
    try has("kind = ? AND key = ? AND state IN (?, ?)", [ref.kind.rawValue, ref.key.rawValue, State.lost.rawValue, State.recovered.rawValue], in: database)
  }

  private static func has(_ condition: String, _ arguments: StatementArguments, in database: Database) throws -> Bool {
    guard try database.tableExists(name) else { return false }
    return try Bool.fetchOne(database, sql: "SELECT EXISTS (SELECT 1 FROM \(name) WHERE \(condition))", arguments: arguments) ?? false
  }

  /// What asks for something to be done, for an observation.
  static func pending(in database: Database) throws -> [String] {
    guard try database.tableExists(name) else { return [] }
    return try String.fetchAll(database, sql: "SELECT kind || key FROM \(name) WHERE NOT \(isWaiting) ORDER BY kind, key")
  }

  static func waitingPages(in database: Database) throws -> [PageID] {
    guard try database.tableExists(name) else { return [] }
    return try String.fetchAll(database, sql: "SELECT DISTINCT page FROM \(name) WHERE \(isWaiting) ORDER BY page").compactMap { PageID($0) }
  }

  static func noted(_ state: State, of kind: String, limit: Int, in database: Database) throws -> [Noted] {
    try noted("kind = ? AND state = ? ORDER BY key LIMIT ?", [kind, state.rawValue, limit], in: database)
  }

  /// A page that is gone and is not itself still to be made anew, since what it left goes on in the new one.
  static func goneSettled(in database: Database) throws -> Noted? {
    try noted(
      "kind = ? AND key NOT IN (SELECT key FROM \(name) WHERE kind = ? AND state = ?) ORDER BY key LIMIT 1", [gone, FolioKind.page.rawValue, State.lost.rawValue], in: database
    ).first
  }

  static func hasLost(in database: Database) throws -> Bool { try has("state = ?", [State.lost.rawValue], in: database) }

  static func noted(_ ref: EntityRef, in database: Database) throws -> Noted? {
    try noted("kind = ? AND key = ?", [ref.kind.rawValue, ref.key.rawValue], in: database).first
  }

  private static func noted(_ condition: String, _ arguments: StatementArguments, in database: Database) throws -> [Noted] {
    guard try database.tableExists(name) else { return [] }
    let rows = try Row.fetchAll(database, sql: "SELECT key, page, members FROM \(name) WHERE \(condition)", arguments: arguments)
    return rows.compactMap { row in PageID(row["page"] as String).map { Noted(key: row["key"], page: $0, members: row["members"]) } }
  }

  /// The ids that come back or have, as they were, by the page they are on.
  static func ids(in database: Database) throws -> [PageID: [UUID]] {
    let rows = try Row.fetchAll(
      database, sql: "SELECT page, key FROM \(name) WHERE state IN (?, ?) AND kind <> ?", arguments: [State.lost.rawValue, State.recovered.rawValue, gone])
    return rows.reduce(into: [:]) { ids, row in
      if let page = PageID(row["page"] as String), let id = UUID(uuidString: row["key"]) { ids[page, default: []].append(id) }
    }
  }

  static func startOver(in database: Database) throws {
    try database.execute(sql: "UPDATE \(name) SET state = ? WHERE state = ?", arguments: [State.lost.rawValue, State.recovered.rawValue])
  }

  static func mark(_ kind: String, _ keys: [String], _ state: State, in database: Database) throws {
    for key in keys { try database.execute(sql: "UPDATE \(name) SET state = ? WHERE kind = ? AND key = ?", arguments: [state.rawValue, kind, key]) }
  }

  static func forget(_ kind: String, _ key: String, in database: Database) throws {
    try database.execute(sql: "DELETE FROM \(name) WHERE kind = ? AND key = ?", arguments: [kind, key])
  }

  static func forgetRecovered(in database: Database) throws { try database.execute(sql: "DELETE FROM \(name) WHERE state = ?", arguments: [State.recovered.rawValue]) }
}
