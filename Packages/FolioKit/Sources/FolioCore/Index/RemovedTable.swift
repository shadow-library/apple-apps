import GRDB
import ShadowStore

/// What a removed record hung from. The other tables hold live records only, and deleting a page for good has to reach what was taken out of it before: a block
/// that was deleted still holds its words and keeps its attachment.
enum RemovedTable {
  static let name = IndexTable.prefix + "removed"

  static let definition = """
    CREATE TABLE \(name) (kind TEXT NOT NULL, key TEXT NOT NULL, owner TEXT NOT NULL, PRIMARY KEY (kind, key)) STRICT, WITHOUT ROWID;
    CREATE INDEX \(name)_owner ON \(name) (owner, kind);
    """

  static func replace(_ owner: String?, of ref: EntityRef, in database: Database) throws {
    try database.execute(sql: "DELETE FROM \(name) WHERE kind = ? AND key = ?", arguments: [ref.kind.rawValue, ref.key.rawValue])
    guard let owner else { return }
    try database.execute(sql: "INSERT INTO \(name) (kind, key, owner) VALUES (?, ?, ?)", arguments: [ref.kind.rawValue, ref.key.rawValue, owner])
  }
}
