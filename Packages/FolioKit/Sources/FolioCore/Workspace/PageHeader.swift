import GRDB
import ShadowCore

/// Everything about one page except its body: what its header, breadcrumb and list of subpages show.
public struct PageHeader: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.page, .block, .tag, .pageTag, .template]

  public struct Child: Sendable, Hashable, Identifiable {
    public let page: PageSummary
    /// Whether a block of the page's body shows it. The others are listed below the body, so that no subpage is ever out of sight.
    public let isInBody: Bool

    public var id: PageID { page.id }
  }

  public let page: PageRecord
  public let standing: PageStanding
  /// The page it is in the trash with; nil when it is not in the trash or was put there itself.
  public let trashedWith: PageSummary?
  /// Where it is, outermost first, without the page.
  public let path: [PageSummary]
  /// In the order they were added.
  public let tags: [TagRecord]
  /// Live pages, folders and databases directly inside it, in order. A database's rows are not among them.
  public let children: [Child]
  /// The database it is a row of; nil for other pages, and for a row whose database is gone.
  public let database: PageSummary?

  public var isFavorite: Bool { page.favorite != nil }
  /// Whether the owner can type in it: a page that is locked, or in the trash, is only read.
  public var isEditable: Bool { !page.isLocked && !standing.isTrashed }

  /// Nil when the page is gone.
  public static func load(_ id: PageID, in reads: IndexReads) throws(FolioError) -> PageHeader? {
    guard let page = try reads.page(id) else { return nil }
    let ancestry = try PageAncestry(of: [id], in: reads)
    let standing = ancestry.standing(of: id)
    let path = ancestry.path(of: id).map(\.summary)
    var trashedWith: PageSummary?
    if case .trashed(let through) = standing, through != id { trashedWith = ancestry.stubs[through]?.summary }
    let isRow = page.place.container.isDatabase
    return PageHeader(
      page: page, standing: standing, trashedWith: trashedWith, path: path, tags: try reads.liveTags(of: id), children: try reads.children(of: id),
      database: isRow ? page.place.container.parent.flatMap { ancestry.stubs[$0]?.summary } : nil)
  }
}

extension IndexReads {
  func liveTags(of page: PageID) throws(FolioError) -> [TagRecord] {
    let links = try pageTags(of: page).sorted { ($0.addedAt, $0.tag) < ($1.addedAt, $1.tag) }
    guard !links.isEmpty else { return [] }
    let tags = try fetch(TagRecord.self, "WHERE key IN (SELECT value FROM json_each(?))", [KeyList.text(links.map(\.tag))])
    let byID = Dictionary(tags.map { ($0.id, $0) }) { first, _ in first }
    return links.compactMap { byID[$0.tag] }
  }

  fileprivate func children(of page: PageID) throws(FolioError) -> [PageHeader.Child] {
    let children = try stubs("WHERE page.owner = ? AND json_extract(page.members, '$.trashed') IS NULL ORDER BY page.rank, page.key", [ContainerKey.text(.page(page))])
    guard !children.isEmpty else { return [] }
    let shown = try run { database in
      try String.fetchSet(
        database, sql: "SELECT target FROM \(LinkTable.name) WHERE target IN (SELECT value FROM json_each(?)) AND page = ? AND kind = ?",
        arguments: [KeyList.text(children.map(\.id)), page.text, LinkKind.embed.rawValue])
    }
    return children.map { PageHeader.Child(page: $0.summary, isInBody: shown.contains($0.id.text)) }
  }
}
