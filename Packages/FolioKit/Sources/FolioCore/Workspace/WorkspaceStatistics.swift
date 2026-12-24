import GRDB
import ShadowCore

/// How much the workspace holds. Pages, folders, databases, rows, blocks and tags count what is live; attachments count every file a page, block or value names,
/// in the trash and in templates too, since those take up space as well.
public struct WorkspaceStatistics: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.page, .block, .cell, .tag, .template]

  public private(set) var pages = 0
  public private(set) var folders = 0
  public private(set) var databases = 0
  public private(set) var rows = 0
  public private(set) var trashed = 0
  public private(set) var blocks = 0
  public private(set) var tags = 0
  /// Files, each counted once however often it is used.
  public private(set) var attachments = 0
  public private(set) var attachmentBytes: Int64 = 0

  public static func load(in reads: IndexReads) throws(FolioError) -> WorkspaceStatistics {
    let ancestry = try PageAncestry(completing: try reads.stubs(""), in: reads)
    let blocks = try reads.run { database in
      try Row.fetchAll(database, sql: "SELECT owner, count(*) FROM \(IndexTable.name(of: .block)) GROUP BY owner").map { ($0[0] as String, $0[1] as Int) }
    }
    var statistics = WorkspaceStatistics()
    for page in ancestry.stubs.values {
      switch (ancestry.standing(of: page.id), page.summary.variant.known) {
      case (.trashed, _): statistics.trashed += 1
      case (.live, _) where page.summary.isRow: statistics.rows += 1
      case (.live, .folder): statistics.folders += 1
      case (.live, .database): statistics.databases += 1
      case (.live, .page), (.live, nil): statistics.pages += 1
      case (.template, _), (.absent, _): break
      }
    }
    for (page, count) in blocks { if let id = PageID(page), ancestry.isLive(id) { statistics.blocks += count } }
    statistics.tags = try reads.run { database in try Int.fetchOne(database, sql: "SELECT count(*) FROM \(IndexTable.name(of: .tag))") ?? 0 }
    let files = try reads.fileSizes()
    statistics.attachments = files.count
    statistics.attachmentBytes = files.values.reduce(0) { $0.addingReportingOverflow($1).partialValue }
    return statistics
  }
}

extension IndexReads {
  /// The bytes of every file a record names, by blob.
  fileprivate func fileSizes() throws(FolioError) -> [String: Int64] {
    let (pages, blocks, cells) = (Self.pageTable, IndexTable.name(of: .block), IndexTable.name(of: .cell))
    return try run { database in
      let files = try Row.fetchCursor(
        database,
        sql: """
          SELECT json_extract(members, '$.attributes.file.blob'), json_extract(members, '$.attributes.file.bytes') FROM \(blocks) WHERE instr(members, '"blob"') > 0
          UNION ALL SELECT json_extract(members, '$.cover.file.blob'), json_extract(members, '$.cover.file.bytes') FROM \(pages) WHERE instr(members, '"blob"') > 0
          UNION ALL SELECT json_extract(file.value, '$.blob'), json_extract(file.value, '$.bytes')
            FROM \(cells) AS cell, json_each(cell.members, '$.value.files') AS file WHERE instr(cell.members, '"blob"') > 0
          """)
      var sizes = [String: Int64]()
      while let row = try files.next() {
        if let blob: String = row[0] { sizes[blob] = max(sizes[blob] ?? 0, Int64.fromDatabaseValue(row[1]) ?? 0) }
      }
      return sizes
    }
  }
}
