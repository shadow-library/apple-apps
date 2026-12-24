import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Texts lost while a sync arrives: replaced by a device that had not seen them, or removed with their block by one. They are noted here and turned into conflict
/// records by `ConflictKeeper`, since a record cannot be written from inside a sync. Local to the device: every one that notices a loss notes it.
enum LostTextTable {
  static let name = "fo_local_lost_text"

  static let definition = """
    CREATE TABLE IF NOT EXISTS \(name) (id TEXT PRIMARY KEY, block TEXT NOT NULL, page TEXT NOT NULL, text TEXT NOT NULL) STRICT, WITHOUT ROWID
    """

  /// The same loss has the same id on every device and at every arrival.
  static func id(of block: BlockID, _ text: BlockText) -> ConflictID {
    ConflictID(derivedID("\(FolioCore.identifier).conflict", "\(block.text)|\(String(decoding: CanonicalJSON.encode(text.version.stored), as: UTF8.self))"))
  }

  /// `before` is the block as the index held it until this change, so what is noted was the block's text on this device at some time.
  static func note(_ before: BlockRecord?, replacedBy state: EntityState?, of ref: EntityRef, in transaction: ReadTransaction) throws {
    guard let entry = BlockRecord.reading(state, of: ref).entry else { return }
    let block = entry.record
    if let lost = before?.text, let winner = block.text, !winner.version.covers(lost.version), winner.text != lost.text { try note(lost, of: block, in: transaction) }
    if entry.isRemoved, let text = block.text, let seen = BlockRecord.versionSeenGoing(state), !seen.covers(text.version) { try note(text, of: block, in: transaction) }
  }

  private static func note(_ lost: BlockText, of block: BlockRecord, in transaction: ReadTransaction) throws {
    let id = id(of: block.id, lost)
    guard !lost.text.isEmpty, try transaction.state(of: id.ref) == nil else { return }
    let database = transaction.database
    try database.execute(sql: definition)
    try database.execute(
      sql: "INSERT OR IGNORE INTO \(name) (id, block, page, text) VALUES (?, ?, ?, ?)",
      arguments: [id.text, block.id.text, block.place.page.text, String(decoding: CanonicalJSON.encode(lost.text.stored), as: UTF8.self)])
  }
}
