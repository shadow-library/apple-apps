import Foundation
import GRDB

/// This device's copy of each catalog source, never synced: the index and updates feed last read with their validators, the shards mirrored with their
/// hashes, one row per novel a shard lists, and the novel manifests last read. `rd_local_catalog_entry_fts` is external-content over the entry rows,
/// kept equal to them by triggers; entries are only inserted and deleted, never updated.
enum CatalogMirrorTables {
  static let source = "rd_local_catalog_source"
  static let shard = "rd_local_catalog_shard"
  static let entry = "rd_local_catalog_entry"
  static let search = "rd_local_catalog_entry_fts"
  static let manifest = "rd_local_catalog_manifest"

  static let perSource = [manifest, entry, shard, source]

  private static let definitions = [
    """
    CREATE TABLE IF NOT EXISTS rd_local_catalog_source (
      source BLOB NOT NULL PRIMARY KEY, index_json TEXT, index_validator TEXT, updates_json TEXT, updates_validator TEXT
    ) STRICT, WITHOUT ROWID
    """,
    """
    CREATE TABLE IF NOT EXISTS rd_local_catalog_shard (
      source BLOB NOT NULL, path TEXT NOT NULL, sha256 TEXT NOT NULL, PRIMARY KEY (source, path)
    ) STRICT, WITHOUT ROWID
    """,
    """
    CREATE TABLE IF NOT EXISTS rd_local_catalog_entry (
      id INTEGER PRIMARY KEY, source BLOB NOT NULL, shard TEXT NOT NULL, novel TEXT NOT NULL, updated_at INTEGER, language TEXT, tag_list TEXT NOT NULL,
      title TEXT NOT NULL, author TEXT NOT NULL, tags TEXT NOT NULL, description TEXT NOT NULL, folded TEXT NOT NULL, entry TEXT NOT NULL,
      UNIQUE (source, shard, novel)
    ) STRICT
    """,
    "CREATE INDEX IF NOT EXISTS rd_local_catalog_entry_novel ON rd_local_catalog_entry (source, novel)",
    "CREATE INDEX IF NOT EXISTS rd_local_catalog_entry_updated ON rd_local_catalog_entry (updated_at)",
    """
    CREATE VIRTUAL TABLE IF NOT EXISTS rd_local_catalog_entry_fts USING fts5(
      title, author, tags, description, content='rd_local_catalog_entry', content_rowid='id', tokenize='trigram remove_diacritics 1'
    )
    """,
    """
    CREATE TRIGGER IF NOT EXISTS rd_local_catalog_entry_inserted AFTER INSERT ON rd_local_catalog_entry BEGIN
      INSERT INTO rd_local_catalog_entry_fts (rowid, title, author, tags, description) VALUES (new.id, new.title, new.author, new.tags, new.description);
    END
    """,
    """
    CREATE TRIGGER IF NOT EXISTS rd_local_catalog_entry_deleted AFTER DELETE ON rd_local_catalog_entry BEGIN
      INSERT INTO rd_local_catalog_entry_fts (rd_local_catalog_entry_fts, rowid, title, author, tags, description)
        VALUES ('delete', old.id, old.title, old.author, old.tags, old.description);
    END
    """,
    """
    CREATE TABLE IF NOT EXISTS rd_local_catalog_manifest (
      source BLOB NOT NULL, novel TEXT NOT NULL, validator TEXT, manifest TEXT NOT NULL, PRIMARY KEY (source, novel)
    ) STRICT, WITHOUT ROWID
    """,
  ]

  static func create(in database: Database) throws {
    for definition in definitions { try database.execute(sql: definition) }
  }

  static func exist(in database: Database) throws -> Bool {
    try [source, shard, entry, search, manifest].allSatisfy { try database.tableExists($0) }
  }

  static func forget(source id: UUID, in database: Database) throws {
    for table in perSource where try database.tableExists(table) {
      try database.execute(sql: "DELETE FROM \(table) WHERE source = ?", arguments: [id])
    }
  }

  static func sources(in database: Database) throws -> Set<UUID> {
    var sources = Set<UUID>()
    for table in perSource where try database.tableExists(table) {
      sources.formUnion(try UUID.fetchAll(database, sql: "SELECT DISTINCT source FROM \(table)"))
    }
    return sources
  }
}
