import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// The vaults this database has synced with, by the replica it last claimed in each, and the one it belongs to now. A device marker cannot tell these apart: it is
/// missing both for a copy of a database, which only its own unsent changes concern, and for a vault that has none of what the database holds.
enum ReplicaVaultTable {
  static let migration = StoreMigration(identifier: "com.shadow.library.shadowsync.lifecycle.2") { db in
    try db.execute(
      sql: """
        CREATE TABLE sync_replica_vault (
          vault TEXT PRIMARY KEY NOT NULL,
          replica TEXT,
          current INTEGER NOT NULL CHECK (current IN (0, 1))
        ) STRICT, WITHOUT ROWID;
        CREATE UNIQUE INDEX sync_replica_vault_current ON sync_replica_vault (current) WHERE current = 1;
        """)
  }

  /// Nil until a replica is claimed, and in a database whose last build did not keep it.
  static func current(in db: Database) throws -> VaultID? {
    guard let text = try String.fetchOne(db, sql: "SELECT vault FROM sync_replica_vault WHERE current = 1") else { return nil }
    guard let vault = VaultID(text) else { throw ReplicaLifecycleError.corruptState("the current vault is not a vault id") }
    return vault
  }

  static func claimed(in db: Database) throws -> [VaultID: ReplicaID] {
    var claimed: [VaultID: ReplicaID] = [:]
    for row in try Row.fetchAll(db, sql: "SELECT vault, replica FROM sync_replica_vault WHERE replica IS NOT NULL") {
      guard let vault = VaultID(row["vault"]), let replica = ReplicaID(row["replica"]) else {
        throw ReplicaLifecycleError.corruptState("a claimed replica is not a replica id")
      }
      claimed[vault] = replica
    }
    return claimed
  }

  static func enter(_ vault: VaultID, in db: Database) throws {
    try db.execute(sql: "UPDATE sync_replica_vault SET current = 0 WHERE current = 1")
    try db.execute(
      sql: "INSERT INTO sync_replica_vault (vault, replica, current) VALUES (?, NULL, 1) ON CONFLICT (vault) DO UPDATE SET current = 1", arguments: [vault.rawValue])
  }

  static func claim(_ replica: ReplicaID, in vault: VaultID, _ db: Database) throws {
    try enter(vault, in: db)
    try db.execute(sql: "UPDATE sync_replica_vault SET replica = ? WHERE vault = ?", arguments: [replica.description, vault.rawValue])
  }
}
