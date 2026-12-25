import GRDB
import ShadowCore
import ShadowStore

/// The replica the database last sent as when the owner attached it to a storage, until the listing there shows whether it holds what that replica sent. A vault can have more
/// than one copy, as after a move, and only in the one that has all of it is it enough to send what is new. The replica attached need not be the one that goes on:
/// a detached database continues as a new one.
enum ReplicaAttachTable {
  static let migration = StoreMigration(identifier: "com.shadow.library.shadowsync.lifecycle.3") { db in
    try db.execute(sql: "CREATE TABLE sync_replica_attach (id INTEGER PRIMARY KEY CHECK (id = 1), replica TEXT NOT NULL) STRICT;")
  }

  /// A note no listing has settled yet stays.
  static func note(_ replica: ReplicaID, in db: Database) throws {
    try db.execute(sql: "INSERT OR IGNORE INTO sync_replica_attach (id, replica) VALUES (1, ?)", arguments: [replica.description])
  }

  static func attached(in db: Database) throws -> ReplicaID? {
    guard let text = try String.fetchOne(db, sql: "SELECT replica FROM sync_replica_attach") else { return nil }
    guard let replica = ReplicaID(text) else { throw ReplicaLifecycleError.corruptState("the attached replica is malformed") }
    return replica
  }

  static func clear(_ db: Database) throws {
    try db.execute(sql: "DELETE FROM sync_replica_attach")
  }
}
