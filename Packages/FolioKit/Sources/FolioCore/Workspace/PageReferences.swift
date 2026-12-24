import GRDB

/// What a link to a page shows now, whatever label it was written with.
public struct PageReference: Sendable, Hashable, Identifiable {
  public let id: PageID
  /// Nil when the page was deleted for good or has not arrived yet.
  public let page: PageSummary?
  public let standing: PageStanding
  /// How it is pointed to; empty when it was asked for by id.
  public let kinds: Set<LinkKind>
}

/// The pages others point to, so that a mention, a page link or a relation shows the title of today and says when its page is in the trash or gone.
public struct PageReferences: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.page, .block, .cell, .template]

  private let references: [PageID: PageReference]

  /// By title.
  public var all: [PageReference] { references.values.sorted { TextOrder.precedes(($0.page?.title ?? "", $0.id.text), ($1.page?.title ?? "", $1.id.text), nil) } }

  public subscript(id: PageID) -> PageReference? { references[id] }

  /// Every page that a page's blocks and values point to.
  public static func load(from page: PageID, in reads: IndexReads) throws(FolioError) -> PageReferences {
    let rows = try reads.run { database in
      try Row.fetchAll(
        database,
        sql: """
          SELECT DISTINCT target, kind FROM \(LinkTable.name) WHERE source IN (
            SELECT key FROM \(IndexTable.name(of: .block)) WHERE owner = ?1 UNION ALL SELECT key FROM \(IndexTable.name(of: .cell)) WHERE owner = ?1)
          """, arguments: [page.text])
    }
    let kinds = rows.reduce(into: [PageID: Set<LinkKind>]()) { kinds, row in
      if let target = PageID(row[0] as String), let kind = LinkKind(rawValue: row[1]) { kinds[target, default: []].insert(kind) }
    }
    return try load(Array(kinds.keys), kinds, in: reads)
  }

  public static func load(_ pages: [PageID], in reads: IndexReads) throws(FolioError) -> PageReferences { try load(pages, [:], in: reads) }

  private static func load(_ pages: [PageID], _ kinds: [PageID: Set<LinkKind>], in reads: IndexReads) throws(FolioError) -> PageReferences {
    let ancestry = try PageAncestry(of: pages, in: reads)
    let references = pages.map { PageReference(id: $0, page: ancestry.stubs[$0]?.summary, standing: ancestry.standing(of: $0), kinds: kinds[$0] ?? []) }
    return PageReferences(references: Dictionary(references.map { ($0.id, $0) }) { first, _ in first })
  }
}
