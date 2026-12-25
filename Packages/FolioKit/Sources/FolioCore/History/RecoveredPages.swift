import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// The new pages this device made of some that another one had deleted for good (`PageRecovery`), until the owner has seen them. Local to the device, which is the one
/// that held what they are made of.
enum RecoveredTable {
  static let name = "fo_local_recovered"

  private static let definition = "CREATE TABLE IF NOT EXISTS \(name) (page TEXT PRIMARY KEY, recovered INTEGER NOT NULL) STRICT, WITHOUT ROWID"

  /// The first time counts: the blocks of a page can come back one by one.
  static func note(_ page: PageID, at now: Int64, in database: Database) throws {
    try database.execute(sql: definition)
    try database.execute(sql: "INSERT OR IGNORE INTO \(name) (page, recovered) VALUES (?, ?)", arguments: [page.text, now])
  }

  static func forget(_ pages: some Sequence<PageID>, in reads: IndexReads) throws(FolioError) {
    try reads.run { database in
      guard try database.tableExists(name) else { return }
      try database.execute(sql: "DELETE FROM \(name) WHERE page IN (SELECT value FROM json_each(?))", arguments: [KeyList.text(pages)])
    }
  }

  static func times(in reads: IndexReads) throws(FolioError) -> [PageID: Int64] {
    try reads.run { database in
      guard try database.tableExists(name) else { return [:] }
      let rows = try Row.fetchAll(database, sql: "SELECT page, recovered FROM \(name)")
      return Dictionary(rows.compactMap { row in PageID(row[0] as String).map { ($0, row[1] as Int64) } }) { first, _ in first }
    }
  }
}

public struct RecoveredPage: Sendable, Hashable, Identifiable {
  public let page: PageSummary
  /// In milliseconds.
  public let recoveredAt: Int64
  /// Where it is, outermost first.
  public let path: [PageSummary]

  public var id: PageID { page.id }
}

/// Pages that came back although another device had deleted them for good, since this one held changes it had not sent. One inside another of them is not listed, nor
/// what the owner has put in the trash.
public struct RecoveredPages: Sendable {
  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  public func observe() -> AsyncThrowingStream<[RecoveredPage], any Error> {
    workspace.store.observeReads(writingTo: [RecoveredTable.name, IndexTable.name(of: .page)]) { transaction in try Self.load(in: IndexReads(transaction)) }
  }

  /// The newest first.
  public static func load(in reads: IndexReads) throws(FolioError) -> [RecoveredPage] {
    let times = try RecoveredTable.times(in: reads)
    guard !times.isEmpty else { return [] }
    let ancestry = try PageAncestry(of: times.keys, in: reads)
    let live = times.filter { ancestry.isLive($0.key) }
    let outermost = live.filter { page, _ in !ancestry.path(of: page).contains { live[$0.id] != nil } }
    return outermost.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.compactMap { page, time in
      ancestry.stubs[page].map { RecoveredPage(page: $0.summary, recoveredAt: time, path: ancestry.path(of: page).map(\.summary)) }
    }
  }

  /// The owner has seen these, and with them what is inside them. What is gone by now is forgotten as well.
  public func dismiss(_ pages: [PageID]) async throws(FolioError) {
    try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      let noted = try RecoveredTable.times(in: reads).keys
      guard !noted.isEmpty else { return }
      let ancestry = try PageAncestry(of: noted, in: reads)
      let seen = Set(pages)
      try RecoveredTable.forget(noted.filter { page in ancestry.stubs[page] == nil || seen.contains(page) || ancestry.path(of: page).contains { seen.contains($0.id) } }, in: reads)
    }
  }
}
