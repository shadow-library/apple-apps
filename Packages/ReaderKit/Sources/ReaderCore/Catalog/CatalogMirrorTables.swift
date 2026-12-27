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
      id INTEGER PRIMARY KEY, source BLOB NOT NULL, shard TEXT NOT NULL, novel TEXT NOT NULL, updated_at INTEGER, language TEXT,
      status TEXT, kind TEXT NOT NULL, chapters INTEGER NOT NULL, words INTEGER, sort_title TEXT NOT NULL, genre_list TEXT NOT NULL, tag_list TEXT NOT NULL,
      title TEXT NOT NULL, author TEXT NOT NULL, genres TEXT NOT NULL, tags TEXT NOT NULL, description TEXT NOT NULL, folded TEXT NOT NULL,
      entry TEXT NOT NULL,
      UNIQUE (source, shard, novel)
    ) STRICT
    """,
    "CREATE INDEX IF NOT EXISTS rd_local_catalog_entry_novel ON rd_local_catalog_entry (source, novel, shard)",
    "CREATE INDEX IF NOT EXISTS rd_local_catalog_entry_updated ON rd_local_catalog_entry (updated_at)",
    "CREATE INDEX IF NOT EXISTS rd_local_catalog_entry_title ON rd_local_catalog_entry (sort_title)",
    """
    CREATE VIRTUAL TABLE IF NOT EXISTS rd_local_catalog_entry_fts USING fts5(
      title, author, genres, tags, description, content='rd_local_catalog_entry', content_rowid='id', tokenize='trigram remove_diacritics 1'
    )
    """,
    """
    CREATE TRIGGER IF NOT EXISTS rd_local_catalog_entry_inserted AFTER INSERT ON rd_local_catalog_entry BEGIN
      INSERT INTO rd_local_catalog_entry_fts (rowid, title, author, genres, tags, description)
        VALUES (new.id, new.title, new.author, new.genres, new.tags, new.description);
    END
    """,
    """
    CREATE TRIGGER IF NOT EXISTS rd_local_catalog_entry_deleted AFTER DELETE ON rd_local_catalog_entry BEGIN
      INSERT INTO rd_local_catalog_entry_fts (rd_local_catalog_entry_fts, rowid, title, author, genres, tags, description)
        VALUES ('delete', old.id, old.title, old.author, old.genres, old.tags, old.description);
    END
    """,
    """
    CREATE TABLE IF NOT EXISTS rd_local_catalog_manifest (
      source BLOB NOT NULL, novel TEXT NOT NULL, validator TEXT, manifest TEXT NOT NULL, PRIMARY KEY (source, novel)
    ) STRICT, WITHOUT ROWID
    """,
  ]

  static func create(in database: Database) throws {
    if try isOutdated(in: database) {
      for table in [search] + perSource where try database.tableExists(table) { try database.execute(sql: "DROP TABLE \(table)") }
    }
    for definition in definitions { try database.execute(sql: definition) }
  }

  static func exist(in database: Database) throws -> Bool {
    try [source, shard, entry, search, manifest].allSatisfy { try database.tableExists($0) } && !isOutdated(in: database)
  }

  /// An entry mirrored before genres were read has lost them, and its shard's hash never changes, so only mirroring everything again brings them back.
  private static func isOutdated(in database: Database) throws -> Bool {
    guard try database.tableExists(entry) else { return false }
    return try !database.columns(in: entry).contains { $0.name == "genre_list" }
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
