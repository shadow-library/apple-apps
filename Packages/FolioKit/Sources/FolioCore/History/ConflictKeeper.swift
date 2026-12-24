import GRDB
import ShadowCore
import ShadowStore

/// Settles the lost texts a sync noted. A text only one device had changed is put back as it was, with the version it had, so that every device writes the same and
/// has nothing left to write once it sees it. One that two devices changed becomes a conflict record, which every device then shows until the owner settles it. What
/// a sync deleted for good before this device could send its changes becomes a new page.
public struct ConflictKeeper: Sendable {
  private static let batch = 200

  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Follows the store and keeps what each sync lost, until its task is cancelled or the store fails. Run one for each open workspace.
  public func follow() async throws(FolioError) {
    // The noted ids rather than how many there are: one that leaves as another comes would not change the number.
    let changes = workspace.store.observeReads(writingTo: [LostTextTable.name, LostRecordTable.name]) { transaction in
      try LostTextTable.ids(in: transaction.database) + LostRecordTable.pending(in: transaction.database)
    }
    do {
      for try await noted in changes where !noted.isEmpty { try await keep() }
    } catch {
      throw .wrapping(error)
    }
  }

  /// Puts back or makes a record of every noted text, and lets go of conflicts whose kept text is the block's text again. Returns how many records it made. A text
  /// whose page has not arrived yet stays noted.
  @discardableResult
  public func keep() async throws(FolioError) -> Int {
    try await PageRecovery(workspace: workspace).run()
    let made = try await settle()
    try await letGoOfSettled()
    return made
  }

  private enum Outcome {
    case done
    case kept
    case waiting
  }

  private func settle() async throws(FolioError) -> Int {
    let ids = try await workspace.read { reads in try reads.run { database in try LostTextTable.ids(in: database) } }
    var made = 0
    for start in stride(from: 0, to: ids.count, by: Self.batch) {
      let batch = ids[start..<min(start + Self.batch, ids.count)]
      made += try await workspace.write { moment, transaction in
        var made = 0
        // One that cannot be read any more is forgotten with the rest.
        var settled = Set(batch)
        for note in try LostTextTable.notes(batch, in: transaction.database) {
          switch try Self.settle(note, at: moment, in: &transaction) {
          case .done: break
          case .kept: made += 1
          case .waiting: settled.remove(note.id)
          }
        }
        try LostTextTable.forget(settled, in: transaction.database)
        return made
      }
    }
    return made
  }

  private static func settle(_ note: LostTextTable.Note, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> Outcome {
    guard let id = ConflictID(note.id) else { return .done }
    let lost = note.lost
    guard case .absent = try ConflictRecord.read(id, in: transaction) else { return .done }
    let state = try state(of: note.block, in: transaction)
    let reading = BlockRecord.reading(state, of: note.block.ref)
    if case .purged = reading { return try settleRecovered(note, at: moment, in: &transaction) }
    if var block = reading.live {
      let current = block.versionedText(at: lost.place)
      if current.version.covers(lost.version) || current.text == lost.text { return .done }
      if lost.version.covers(current.version) {
        block.setText(lost.text, at: lost.place, version: lost.version)
        try block.save(in: &transaction)
        return .done
      }
    } else if BlockRecord.versionsSeenGoing(state)?[lost.place].covers(lost.version) ?? false {
      return .done
    }
    guard !lost.text.isEmpty else { return .done }
    let page = reading.entry?.record.place.page ?? note.page
    switch try PageRecord.read(page, in: transaction) {
    case .purged: return .done
    case .absent: return .waiting
    case .readable, .unreadable:
      try ConflictRecord(id: id, page: page, block: note.block, place: lost.place, text: lost.text, keptAt: moment.millis).create(in: &transaction)
      return .kept
    }
  }

  /// The block can have been deleted for good after its text was lost, and have been made anew.
  private static func settleRecovered(_ note: LostTextTable.Note, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> Outcome {
    guard let new = try PageRecovery.reborn(note.block.ref, in: transaction) else { return .done }
    let block = BlockID(new)
    guard case .readable = try BlockRecord.read(block, in: transaction) else { return .done }
    let page = try PageRecovery.reborn(note.page.ref, in: transaction).map { PageID($0) } ?? note.page
    let moved = LostTextTable.Note(id: LostTextTable.id(of: block, note.lost).text, block: block, page: page, lost: note.lost)
    return try settle(moved, at: moment, in: &transaction)
  }

  private static func state(of block: BlockID, in transaction: borrowing WriteTransaction) throws(FolioError) -> EntityState? {
    do throws(StoreError) {
      return try transaction.state(of: block.ref)
    } catch {
      throw .wrapping(error)
    }
  }

  /// A conflict asks which of two texts to keep, so one whose block says what was kept, typed again or brought back, has nothing left to ask.
  private func letGoOfSettled() async throws(FolioError) {
    let settled = try await workspace.read { reads in
      let conflicts = try reads.all(ConflictRecord.self)
      let blocks = try reads.blocks(conflicts.map(\.block))
      return conflicts.filter { $0.isSettled(by: blocks[$0.block]) }.map(\.id)
    }
    guard !settled.isEmpty else { return }
    try await workspace.write { _, transaction in
      for id in settled {
        guard let conflict = try ConflictRecord.read(id, in: transaction).live else { continue }
        // The block may have been typed in since it was read.
        if conflict.isSettled(by: try BlockRecord.read(conflict.block, in: transaction).live) { try ConflictRecord.remove(id, in: &transaction) }
      }
    }
  }
}

extension ConflictRecord {
  /// Whether the text it is about says what was kept. No block is one that is gone.
  func isSettled(by block: BlockRecord?) -> Bool {
    guard let block else { return false }
    if case .unknown = place { return false }
    return (place != nil || block.text != nil) && block.text(at: place) == text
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
