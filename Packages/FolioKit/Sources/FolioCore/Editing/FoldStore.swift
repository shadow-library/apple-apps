import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Which toggles are closed on this device. A block without a row is open.
public struct FoldStore: Sendable {
  static let table = "fo_local_fold"

  private static let definition = """
    CREATE TABLE IF NOT EXISTS \(table) (page TEXT NOT NULL, block TEXT NOT NULL, PRIMARY KEY (page, block)) STRICT, WITHOUT ROWID
    """

  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  public func folded(on page: PageID) async throws(FolioError) -> Set<BlockID> { try await workspace.read { try Self.folded(on: page, in: $0) } }

  public static func folded(on page: PageID, in reads: IndexReads) throws(FolioError) -> Set<BlockID> {
    try reads.run { database in
      guard try database.tableExists(table) else { return [] }
      return Set(try String.fetchAll(database, sql: "SELECT block FROM \(table) WHERE page = ?", arguments: [page.text]).compactMap { BlockID($0) })
    }
  }

  /// Keeps the closed blocks of a page in place of those kept before.
  public func save(_ folded: Set<BlockID>, on page: PageID) async throws(FolioError) {
    guard try await self.folded(on: page) != folded else { return }
    try await workspace.write { _, transaction in
      let database = transaction.database
      try database.execute(sql: Self.definition)
      try database.execute(sql: "DELETE FROM \(Self.table) WHERE page = ?", arguments: [page.text])
      let statement = try database.makeStatement(sql: "INSERT INTO \(Self.table) (page, block) VALUES (?, ?)")
      for block in folded { try statement.execute(arguments: [page.text, block.text]) }
    }
  }

  /// Forgets a page's folds, in the write that deletes the page forever.
  static func forget(_ page: PageID, in database: Database) throws {
    guard try database.tableExists(table) else { return }
    try database.execute(sql: "DELETE FROM \(table) WHERE page = ?", arguments: [page.text])
  }

  /// Forgets the folds of blocks that are gone, however they went, and returns how many.
  @discardableResult
  public func cleanUp() async throws(FolioError) -> Int {
    let blocks = IndexTable.name(of: .block)
    let gone = "NOT EXISTS (SELECT 1 FROM \(blocks) WHERE \(blocks).key = \(Self.table).block AND \(blocks).owner = \(Self.table).page)"
    let count = try await workspace.read { reads in
      try reads.run { database in try database.tableExists(Self.table) ? Int.fetchOne(database, sql: "SELECT COUNT(*) FROM \(Self.table) WHERE \(gone)") ?? 0 : 0 }
    }
    guard count > 0 else { return 0 }
    return try await workspace.write { _, transaction in
      try transaction.database.execute(sql: "DELETE FROM \(Self.table) WHERE \(gone)")
      return transaction.database.changesCount
    }
  }
}
