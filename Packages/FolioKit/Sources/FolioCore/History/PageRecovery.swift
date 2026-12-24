import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Makes new pages of what a sync deleted for good before this device could send what the owner had done to it (`LostPageTable`). Several devices can come to make
/// the same page, so its ids are derived from the deleted ones and it is stamped as older than any edit.
struct PageRecovery {
  private static let batch = 500

  let workspace: FolioWorkspace

  func run() async throws(FolioError) {
    guard try await workspace.read({ reads in try reads.run { try !Self.noted(limit: 1, in: $0).isEmpty } }) else { return }
    while try await workspace.write({ moment, transaction in try Self.recover(at: moment, in: &transaction) }) {}
  }

  struct Noted {
    let kind: String
    let key: String
    let page: PageID
    let members: String
  }

  /// The pages come before the blocks that go on them.
  static func noted(limit: Int = batch, in database: Database) throws -> [Noted] {
    guard try database.tableExists(LostPageTable.name) else { return [] }
    return try Row.fetchAll(database, sql: "SELECT kind, key, page, members FROM \(LostPageTable.name) ORDER BY kind DESC, key LIMIT ?", arguments: [limit]).compactMap { row in
      PageID(row["page"] as String).map { Noted(kind: row["kind"], key: row["key"], page: $0, members: row["members"]) }
    }
  }

  /// Returns whether there may be more.
  private static func recover(at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> Bool {
    let reads = IndexReads(transaction)
    let records = try reads.run { try noted(in: $0) }
    for record in records {
      if record.kind == FolioKind.page.rawValue {
        if let page = IndexReads.decode(PageRecord.self, key: record.key, members: record.members) { try create(page, at: moment, in: &transaction) }
      } else if let block = IndexReads.decode(BlockRecord.self, key: record.key, members: record.members) {
        // Its page may never have been readable here.
        try create(PageRecord(id: record.page, createdAt: moment.millis, place: PagePlace(.workspace, rank: .first)), at: moment, in: &transaction)
        try create(block, from: record.page, in: &transaction)
      }
      try reads.run { try $0.execute(sql: "DELETE FROM \(LostPageTable.name) WHERE kind = ? AND key = ?", arguments: [record.kind, record.key]) }
    }
    return records.count == batch
  }

  /// A database comes back as a page, since its columns and views are gone, and what was inside a page that is not recovered goes to the top of the workspace.
  private static func create(_ lost: PageRecord, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    let id = recovered(lost.id)
    let found = try PageRecord.read(id, in: transaction)
    if case .purged = found { return }
    // Also when another device has made it already, since this one adds what it had.
    try IndexReads(transaction).run { try RecoveredTable.note(id, at: moment.millis, in: $0) }
    guard case .absent = found else { return }
    let container = lost.place.container.parent.map { PageContainer.page(recovered($0)) } ?? .workspace
    let page = PageRecord(
      id: id, variant: lost.variant.known == .folder ? .folder : .page, createdAt: lost.createdAt, title: lost.title, icon: lost.icon, cover: lost.cover,
      place: PagePlace(container, rank: lost.place.rank), summary: lost.summary, editedAt: moment.millis, layout: lost.layout)
    try transaction.stamped(as: .beforeAnyEdit("recovered", id.text)) { transaction throws(FolioError) in _ = try page.create(in: &transaction) }
  }

  private static func create(_ lost: BlockRecord, from page: PageID, in transaction: inout WriteTransaction) throws(FolioError) {
    let id = recovered(lost.id)
    if case .absent = try BlockRecord.read(id, in: transaction) {
      let block = BlockRecord(
        id: id, place: BlockPlace(page: recovered(page), parent: lost.place.parent.map { recovered($0) }, rank: lost.place.rank), type: lost.type, text: lost.text,
        attributes: lost.attributes, isChecked: lost.isChecked)
      try transaction.stamped(as: .beforeAnyEdit("recovered", id.text)) { transaction throws(FolioError) in _ = try block.create(in: &transaction) }
    }
    // One the deleting device never had would stay behind on a page that is gone.
    guard case .purged = try PageRecord.read(page, in: transaction), case .readable = try BlockRecord.read(lost.id, in: transaction) else { return }
    try BlockRecord.purge(lost.id.ref, in: &transaction)
  }

  static func recovered<Scope>(_ id: FolioID<Scope>) -> FolioID<Scope> { FolioID(derivedID("\(FolioCore.identifier).recovered", id.text)) }
}
