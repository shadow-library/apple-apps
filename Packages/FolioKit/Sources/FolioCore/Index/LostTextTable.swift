import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Texts lost while a sync arrives: replaced by a device that had not seen them, or removed with their block by one. A block's caption and cells lie in one field, so
/// one device's words also go when the other changed only the cell beside them. They are noted here for `ConflictKeeper`, which puts back what nobody else changed
/// and turns the rest into conflict records, since a record cannot be written from inside a sync. Local to the device: every one that notices a loss notes it.
enum LostTextTable {
  static let name = "fo_local_lost_text"

  /// `place` is null for a block's own text.
  static let definition = """
    CREATE TABLE IF NOT EXISTS \(name) (
      id TEXT PRIMARY KEY, block TEXT NOT NULL, page TEXT NOT NULL, place TEXT, text TEXT NOT NULL, version TEXT NOT NULL
    ) STRICT, WITHOUT ROWID
    """

  struct Note {
    let id: String
    let block: BlockID
    let page: PageID
    let lost: VersionedText
  }

  /// The same loss has the same id on every device and at every arrival.
  static func id(of block: BlockID, _ lost: VersionedText) -> ConflictID {
    let parts = [block.text] + (lost.place.map { [text(of: $0)] } ?? []) + [text(of: lost.version)]
    return ConflictID(derivedID("\(FolioCore.identifier).conflict", parts.joined(separator: "|")))
  }

  /// `before` is the block as the index held it until this change, so what is noted was in the block on this device at some time.
  static func note(_ before: BlockRecord?, replacedBy state: EntityState?, of ref: EntityRef, in transaction: ReadTransaction) throws {
    guard let entry = BlockRecord.reading(state, of: ref).entry else { return }
    let block = entry.record
    for lost in before?.versionedTexts ?? [] {
      let winner = block.versionedText(at: lost.place)
      guard !winner.version.covers(lost.version), winner.text != lost.text else { continue }
      // An emptied text says something only where nobody else wrote.
      if !lost.text.isEmpty || lost.version.covers(winner.version) { try note(lost, of: block, in: transaction) }
    }
    guard entry.isRemoved, let seen = BlockRecord.versionsSeenGoing(state) else { return }
    for text in block.versionedTexts where !seen[text.place].covers(text.version) && !text.text.isEmpty { try note(text, of: block, in: transaction) }
  }

  private static func note(_ lost: VersionedText, of block: BlockRecord, in transaction: ReadTransaction) throws {
    let id = id(of: block.id, lost)
    guard try transaction.state(of: id.ref) == nil else { return }
    let database = transaction.database
    try database.execute(sql: definition)
    try database.execute(
      sql: "INSERT OR IGNORE INTO \(name) (id, block, page, place, text, version) VALUES (?, ?, ?, ?, ?, ?)",
      arguments: [id.text, block.id.text, block.place.page.text, lost.place.map(text(of:)), text(of: lost.text), text(of: lost.version)])
  }

  static func holdsAny(of page: PageID, in database: Database) throws -> Bool {
    guard try database.tableExists(name) else { return false }
    return try Bool.fetchOne(database, sql: "SELECT EXISTS (SELECT 1 FROM \(name) WHERE page = ?)", arguments: [page.text]) ?? false
  }

  static func ids(in database: Database) throws -> [String] {
    guard try database.tableExists(name) else { return [] }
    return try String.fetchAll(database, sql: "SELECT id FROM \(name) ORDER BY id")
  }

  static func notes(_ ids: some Collection<String>, in database: Database) throws -> [Note] {
    try Row.fetchAll(database, sql: "SELECT * FROM \(name) WHERE id IN (\(databaseQuestionMarks(count: ids.count))) ORDER BY id", arguments: StatementArguments(ids)).compactMap(
      note)
  }

  static func forget(_ ids: some Collection<String>, in database: Database) throws {
    try database.execute(sql: "DELETE FROM \(name) WHERE id IN (\(databaseQuestionMarks(count: ids.count)))", arguments: StatementArguments(ids))
  }

  private static func note(_ row: Row) -> Note? {
    guard let block = BlockID(row["block"] as String), let page = PageID(row["page"] as String), let text = json(row["text"]).flatMap(RichText.init(stored:)),
      let version = json(row["version"]).flatMap(TextVersion.init(stored:))
    else { return nil }
    let place = (row["place"] as String?).flatMap(json).flatMap(AttributePlace.init(stored:))
    return Note(id: row["id"], block: block, page: page, lost: VersionedText(place: place, text: text, version: version))
  }

  private static func text(of value: some StoredValue) -> String { String(decoding: CanonicalJSON.encode(value.stored), as: UTF8.self) }
  private static func json(_ text: String) -> JSONValue? { try? CanonicalJSON.decode(Data(text.utf8), mode: .lenient) }
}
