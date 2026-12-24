import Foundation
import GRDB
import ShadowStore

/// The pages opened on this device, for the list of recent ones and for ranking what is looked for. Other devices never see it.
enum RecentTable {
  static let name = "fo_local_recent"
  static let maximumCount = 100

  private static let definition = "CREATE TABLE IF NOT EXISTS \(name) (page TEXT PRIMARY KEY, opened INTEGER NOT NULL) STRICT, WITHOUT ROWID"

  static func note(_ page: PageID, at now: Int64, in database: Database) throws {
    try database.execute(sql: definition)
    try database.execute(sql: "INSERT INTO \(name) (page, opened) VALUES (?, ?) ON CONFLICT (page) DO UPDATE SET opened = excluded.opened", arguments: [page.text, now])
    try database.execute(sql: "DELETE FROM \(name) WHERE page NOT IN (SELECT key FROM \(IndexReads.pageTable))")
    try database.execute(sql: "DELETE FROM \(name) WHERE page NOT IN (SELECT page FROM \(name) ORDER BY opened DESC, page LIMIT \(maximumCount))")
  }

  static func forget(_ pages: some Sequence<PageID>, in reads: IndexReads) throws(FolioError) {
    try reads.run { database in
      guard try database.tableExists(name) else { return }
      try database.execute(sql: "DELETE FROM \(name) WHERE page IN (SELECT value FROM json_each(?))", arguments: [KeyList.text(pages)])
    }
  }

  static func clear(in database: Database) throws { if try database.tableExists(name) { try database.execute(sql: "DELETE FROM \(name)") } }

  /// When each page was last opened, in milliseconds.
  static func times(in reads: IndexReads) throws(FolioError) -> [PageID: Int64] {
    try reads.run { database in
      guard try database.tableExists(name) else { return [:] }
      let rows = try Row.fetchAll(database, sql: "SELECT page, opened FROM \(name)")
      return Dictionary(rows.compactMap { row in PageID(row[0] as String).map { ($0, row[1] as Int64) } }) { first, _ in first }
    }
  }
}

/// A page with when it was opened here or edited anywhere, in milliseconds.
public struct RecentPage: Sendable, Hashable, Identifiable {
  public let page: PageSummary
  public let time: Int64
  /// Where it is, outermost first.
  public let path: [PageSummary]

  public var id: PageID { page.id }
}

/// Recently opened pages, which this device alone knows, and recently edited ones. Neither lists what is in the trash or part of a template.
public struct RecentPages: Sendable {
  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Call it when a page is shown.
  public func noteOpened(_ page: PageID) async throws(FolioError) {
    try await workspace.write { moment, transaction in try RecentTable.note(page, at: moment.millis, in: transaction.database) }
  }

  public func clear() async throws(FolioError) { try await workspace.write { _, transaction in try RecentTable.clear(in: transaction.database) } }

  public func observeOpened(limit: Int = 20) -> AsyncThrowingStream<[RecentPage], any Error> {
    workspace.store.observeReads(writingTo: [RecentTable.name, IndexTable.name(of: .page)]) { transaction in try Self.opened(limit: limit, in: IndexReads(transaction)) }
  }

  public static func opened(limit: Int = 20, in reads: IndexReads) throws(FolioError) -> [RecentPage] {
    let times = try RecentTable.times(in: reads)
    guard !times.isEmpty else { return [] }
    let ancestry = try PageAncestry(of: times.keys, in: reads)
    let live = times.filter { ancestry.isLive($0.key) }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    return live.prefix(max(limit, 0)).compactMap { id, time in ancestry.recent(id, time) }
  }

  /// The pages edited last on any device, folders left out. Observe `.page`.
  public static func edited(limit: Int = 20, in reads: IndexReads) throws(FolioError) -> [RecentPage] {
    let limit = max(limit, 0)
    var found = [RecentPage]()
    var offset = 0
    let size = limit * 2 + 20
    while found.count < limit {
      let stubs = try reads.stubs(
        """
        WHERE json_extract(page.members, '$.trashed') IS NULL AND json_extract(page.members, '$.variant') <> ?
        ORDER BY coalesce(json_extract(page.members, '$.edited_at'), json_extract(page.members, '$.created_at')) DESC, page.key LIMIT ? OFFSET ?
        """, [PageVariant.folder.rawValue, size, offset])
      let ancestry = try PageAncestry(completing: stubs, in: reads)
      found += stubs.filter { ancestry.isLive($0.id) }.compactMap { ancestry.recent($0.id, $0.editedAt) }
      guard stubs.count == size else { break }
      offset += size
    }
    return Array(found.prefix(limit))
  }
}

extension PageAncestry {
  fileprivate func recent(_ id: PageID, _ time: Int64) -> RecentPage? {
    stubs[id].map { RecentPage(page: $0.summary, time: time, path: path(of: id).map(\.summary)) }
  }
}
