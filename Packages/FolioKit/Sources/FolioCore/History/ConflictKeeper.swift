import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Turns the lost texts a sync noted into conflict records, which every device then shows until the owner settles them, and what it deleted unseen into new pages.
public struct ConflictKeeper: Sendable {
  private static let batch = 200

  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Follows the store and keeps what each sync lost, until its task is cancelled or the store fails. Run one for each open workspace.
  public func follow() async throws(FolioError) {
    // The noted ids rather than how many there are: one that leaves as another comes would not change the number.
    let changes = workspace.store.observeReads(writingTo: [LostTextTable.name, LostPageTable.name]) { transaction in
      try Self.noted(in: transaction.database).map(\.id) + PageRecovery.noted(in: transaction.database).map(\.key)
    }
    do {
      for try await noted in changes where !noted.isEmpty { try await keep() }
    } catch {
      throw .wrapping(error)
    }
  }

  /// Makes a record of every noted text that has none, and lets go of conflicts whose kept text is the block's text again. Returns how many records it made. A text
  /// whose page has not arrived yet stays noted.
  @discardableResult
  public func keep() async throws(FolioError) -> Int {
    try await PageRecovery(workspace: workspace).run()
    var made = 0
    var after = ""
    while true {
      let (count, last) = try await workspace.write { [after] moment, transaction in
        let texts = try Self.noted(after: after, limit: Self.batch, in: transaction.database)
        var made = 0
        for text in texts where try Self.keep(text, at: moment, in: &transaction, made: &made) {
          try transaction.database.execute(sql: "DELETE FROM \(LostTextTable.name) WHERE id = ?", arguments: [text.id])
        }
        return (made, texts.last?.id)
      }
      made += count
      guard let last else { break }
      after = last
    }
    try await letGoOfSettled()
    return made
  }

  private struct Noted {
    let id: String
    let block: String
    let page: String
    let text: String
  }

  /// Whether the note is done with.
  private static func keep(_ noted: Noted, at moment: EditMoment, in transaction: inout WriteTransaction, made: inout Int) throws(FolioError) -> Bool {
    guard let id = ConflictID(noted.id), let block = BlockID(noted.block), let page = PageID(noted.page),
      let json = try? CanonicalJSON.decode(Data(noted.text.utf8), mode: .lenient), let text = RichText(stored: json)
    else { return true }
    guard case .absent = try ConflictRecord.read(id, in: transaction) else { return true }
    let reading = try BlockRecord.read(block, in: transaction)
    if case .purged = reading { return true }
    let current = reading.entry?.record.place.page ?? page
    switch try PageRecord.read(current, in: transaction) {
    case .purged: return true
    case .absent: return false
    case .readable, .unreadable:
      try ConflictRecord(id: id, page: current, block: block, text: text, keptAt: moment.millis).create(in: &transaction)
      made += 1
      return true
    }
  }

  /// A conflict asks which of two texts to keep, so one whose block says what was kept, typed again or brought back, has nothing left to ask.
  private func letGoOfSettled() async throws(FolioError) {
    let settled = try await workspace.read { reads in
      let conflicts = try reads.all(ConflictRecord.self)
      let blocks = try reads.blocks(conflicts.map(\.block))
      return conflicts.filter { blocks[$0.block]?.text?.text == $0.text }.map(\.id)
    }
    guard !settled.isEmpty else { return }
    try await workspace.write { _, transaction in
      for id in settled {
        guard let conflict = try ConflictRecord.read(id, in: transaction).live else { continue }
        // The block may have been typed in since it was read.
        if try BlockRecord.read(conflict.block, in: transaction).live?.text?.text == conflict.text { try ConflictRecord.remove(id, in: &transaction) }
      }
    }
  }

  private static func noted(after id: String = "", limit: Int = batch, in database: Database) throws -> [Noted] {
    guard try database.tableExists(LostTextTable.name) else { return [] }
    return try Row.fetchAll(database, sql: "SELECT id, block, page, text FROM \(LostTextTable.name) WHERE id > ? ORDER BY id LIMIT ?", arguments: [id, limit]).map { row in
      Noted(id: row["id"], block: row["block"], page: row["page"], text: row["text"])
    }
  }
}

extension IndexReads {
  /// The live ones among these blocks.
  func blocks(_ ids: some Sequence<BlockID>) throws(FolioError) -> [BlockID: BlockRecord] {
    try records(BlockRecord.self, keys: Set(ids).map(\.ref.key.rawValue)).reduce(into: [:]) { $0[$1.id] = $1 }
  }

  /// Those of these pages the index has.
  func pages(_ ids: some Sequence<PageID>) throws(FolioError) -> [PageID: PageRecord] {
    try records(PageRecord.self, keys: Set(ids).map(\.ref.key.rawValue)).reduce(into: [:]) { $0[$1.id] = $1 }
  }

  private func records<Record: IndexedRecord>(_: Record.Type, keys: [String]) throws(FolioError) -> [Record] {
    var records = [Record]()
    for start in stride(from: 0, to: keys.count, by: 500) {
      let batch = keys[start..<min(start + 500, keys.count)]
      records += try fetch(Record.self, "WHERE key IN (\(databaseQuestionMarks(count: batch.count)))", StatementArguments(batch))
    }
    return records
  }
}
