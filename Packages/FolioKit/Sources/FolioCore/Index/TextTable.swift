import GRDB
import ShadowCore

public enum TextSource: String, CaseIterable, Hashable, Sendable {
  case title
  case summary
  case block
  case cell
}

/// The words of every title, block and cell, one row each, with a trigram index over them, so that a word is found from any part of it and in any script.
enum TextTable {
  static let name = IndexTable.prefix + "text"
  static let search = IndexTable.prefix + "search"

  // Rows are only inserted and deleted, never updated, so the external-content index needs no update trigger.
  static let definition = """
    CREATE TABLE \(name) (id INTEGER PRIMARY KEY, source TEXT NOT NULL, field TEXT NOT NULL, page TEXT NOT NULL, text TEXT NOT NULL) STRICT;
    CREATE UNIQUE INDEX \(name)_source ON \(name) (source, field);
    CREATE INDEX \(name)_page ON \(name) (page);
    CREATE VIRTUAL TABLE \(search) USING fts5(text, content='\(name)', content_rowid='id', tokenize='trigram remove_diacritics 1');
    CREATE TRIGGER \(name)_inserted AFTER INSERT ON \(name) BEGIN INSERT INTO \(search) (rowid, text) VALUES (new.id, new.text); END;
    CREATE TRIGGER \(name)_deleted AFTER DELETE ON \(name) BEGIN INSERT INTO \(search) (\(search), rowid, text) VALUES ('delete', old.id, old.text); END;
    """

  static func replace(_ text: String?, of field: TextSource, from source: String, on page: PageID?, in database: Database) throws {
    let stored = try Row.fetchOne(database, sql: "SELECT page, text FROM \(name) WHERE source = ? AND field = ?", arguments: [source, field.rawValue])
    let text = text.flatMap { $0.isEmpty ? nil : $0 }
    if let stored, let text, let page, stored["page"] == page.text, (stored["text"] as String).utf8.elementsEqual(text.utf8) { return }
    if stored != nil { try database.execute(sql: "DELETE FROM \(name) WHERE source = ? AND field = ?", arguments: [source, field.rawValue]) }
    guard let text, let page else { return }
    try database.execute(sql: "INSERT INTO \(name) (source, field, page, text) VALUES (?, ?, ?, ?)", arguments: [source, field.rawValue, page.text, text])
  }

  static func words(of block: BlockRecord) -> String {
    let attributes = block.attributes
    var parts = [block.text?.text.plain ?? "", attributes.caption.plain]
    switch block.type.known {
    case .tableRow: parts += attributes.cells.sorted { $0.key < $1.key }.map(\.value.plain)
    case .bookmark: parts += [attributes.linkTitle, attributes.linkSummary, attributes.url].compactMap(\.self)
    case .image, .file: parts.append(attributes.file?.name ?? "")
    default: break
    }
    return parts.filter { !$0.isEmpty }.joined(separator: "\n")
  }

  static func words(of cell: CellRecord) -> String {
    switch cell.value {
    case .text(let text): text.plain
    case .url(let text), .email(let text), .phone(let text): text
    case .number(let number): DecimalText.string(number)
    case .files(let files): files.map(\.name).joined(separator: "\n")
    default: ""
    }
  }
}
