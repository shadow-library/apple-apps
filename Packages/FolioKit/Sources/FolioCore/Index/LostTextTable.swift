import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Texts of this device that another device replaced without having seen them, noted while the replacement arrives and turned into conflict records by
/// `ConflictKeeper`, since a record cannot be written from inside a sync. Local to the device: the note is made where the lost text was written.
enum LostTextTable {
  static let name = "fo_local_lost_text"

  static let definition = """
    CREATE TABLE IF NOT EXISTS \(name) (id TEXT PRIMARY KEY, block TEXT NOT NULL, page TEXT NOT NULL, text TEXT NOT NULL) STRICT, WITHOUT ROWID
    """

  /// The same loss has the same id on every device and at every arrival.
  static func id(of block: BlockID, _ text: BlockText) -> ConflictID {
    ConflictID(derivedID("\(FolioCore.identifier).conflict", "\(block.text)|\(String(decoding: CanonicalJSON.encode(text.version.stored), as: UTF8.self))"))
  }

  static func note(_ merged: BlockRecord, own state: EntityState?, in transaction: ReadTransaction) throws {
    guard case .record(let own) = state, let json = own[field: BlockField.text.rawValue]?.value, let mine = BlockText(stored: json), let winner = merged.text,
      !mine.text.isEmpty, !winner.version.covers(mine.version), winner.text != mine.text
    else { return }
    let id = id(of: merged.id, mine)
    guard try transaction.state(of: id.ref) == nil else { return }
    let database = transaction.database
    try database.execute(sql: definition)
    try database.execute(
      sql: "INSERT OR IGNORE INTO \(name) (id, block, page, text) VALUES (?, ?, ?, ?)",
      arguments: [id.text, merged.id.text, merged.place.page.text, String(decoding: CanonicalJSON.encode(mine.text.stored), as: UTF8.self)])
  }
}
