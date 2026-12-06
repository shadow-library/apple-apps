import Foundation
import GRDB

enum SearchTables {
  static let formatVersion = 1
  static let chapter = "rd_local_search_chapter"
  static let paragraph = "rd_local_search_paragraph"
  static let text = "rd_local_search_text"
  static let shadowSizes = [text + "_data": "block", text + "_idx": "term", text + "_docsize": "sz"]

  // Paragraph rows are only inserted and deleted, never updated, so the external-content index needs no update trigger.
  private static let definitions = [
    """
    CREATE TABLE IF NOT EXISTS \(chapter) (
      novel TEXT NOT NULL, chapter TEXT NOT NULL, sha256 TEXT NOT NULL, format INTEGER NOT NULL, paragraphs INTEGER NOT NULL, indexed_at INTEGER NOT NULL,
      PRIMARY KEY (novel, chapter)
    ) STRICT, WITHOUT ROWID
    """,
    """
    CREATE TABLE IF NOT EXISTS \(paragraph) (
      id INTEGER PRIMARY KEY, novel TEXT NOT NULL, chapter TEXT NOT NULL, position INTEGER NOT NULL, hash TEXT NOT NULL, text TEXT NOT NULL
    ) STRICT
    """,
    "CREATE UNIQUE INDEX IF NOT EXISTS \(paragraph)_position ON \(paragraph) (novel, chapter, position)",
    "CREATE VIRTUAL TABLE IF NOT EXISTS \(text) USING fts5(text, content='\(paragraph)', content_rowid='id', tokenize='trigram remove_diacritics 1')",
    """
    CREATE TRIGGER IF NOT EXISTS \(paragraph)_inserted AFTER INSERT ON \(paragraph) BEGIN
      INSERT INTO \(text) (rowid, text) VALUES (new.id, new.text);
    END
    """,
    """
    CREATE TRIGGER IF NOT EXISTS \(paragraph)_deleted AFTER DELETE ON \(paragraph) BEGIN
      INSERT INTO \(text) (\(text), rowid, text) VALUES ('delete', old.id, old.text);
    END
    """,
  ]

  static func create(in database: Database) throws {
    for definition in definitions { try database.execute(sql: definition) }
  }

  static func dropIfFormatDiffers(in database: Database) throws {
    guard try database.tableExists(chapter) else { return }
    guard try Int.fetchOne(database, sql: "SELECT 1 FROM \(chapter) WHERE format <> ? LIMIT 1", arguments: [formatVersion]) != nil else { return }
    try drop(in: database)
  }

  static func exist(in database: Database) throws -> Bool {
    try database.tableExists(chapter) && database.tableExists(paragraph) && database.tableExists(text)
  }

  static func drop(in database: Database) throws {
    try database.execute(sql: "DROP TABLE IF EXISTS \(text)")
    try database.execute(sql: "DROP TABLE IF EXISTS \(paragraph)")
    try database.execute(sql: "DROP TABLE IF EXISTS \(chapter)")
  }

  static func milliseconds(_ date: Date) -> Int64 {
    Int64(exactly: (date.timeIntervalSince1970 * 1000).rounded(.down)) ?? 0
  }
}
