import GRDB
import ShadowStore

/// The records the index leaves out because this build cannot read them, so that they can be counted without loading the workspace.
enum FaultTable {
  static let name = IndexTable.prefix + "fault"

  static let definition = "CREATE TABLE \(name) (kind TEXT NOT NULL, key TEXT NOT NULL, reason TEXT NOT NULL, PRIMARY KEY (kind, key)) STRICT, WITHOUT ROWID"

  static func holds(_ ref: EntityRef, in database: Database) throws -> Bool {
    try Bool.fetchOne(database, sql: "SELECT EXISTS (SELECT 1 FROM \(name) WHERE kind = ? AND key = ?)", arguments: [ref.kind.rawValue, ref.key.rawValue]) ?? false
  }

  static func replace(_ fault: FolioUnreadable?, of ref: EntityRef, in database: Database) throws {
    if let fault {
      try database.cachedStatement(sql: "INSERT OR REPLACE INTO \(name) (kind, key, reason) VALUES (?, ?, ?)").execute(arguments: [ref.kind.rawValue, ref.key.rawValue, fault.code])
    } else {
      try database.cachedStatement(sql: "DELETE FROM \(name) WHERE kind = ? AND key = ?").execute(arguments: [ref.kind.rawValue, ref.key.rawValue])
    }
  }
}
