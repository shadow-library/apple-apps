import ShadowCore

/// What is in the trash, the newest first. A page put there by itself is listed even when it is inside another one that is; what merely went along with its parent
/// is not.
public struct TrashList: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.page, .template, .settings]

  public struct Item: Sendable, Hashable, Identifiable {
    public let page: PageSummary
    /// In milliseconds.
    public let trashedAt: Int64
    /// When it is deleted for good; nil when the workspace keeps the trash.
    public let expiresAt: Int64?
    /// Where it was, outermost first.
    public let path: [PageSummary]
    /// Whether it goes back there. Otherwise restoring puts it at the top of the workspace, since the page it was in is gone or in the trash too.
    public let hasHome: Bool
    /// How many pages and rows are inside it and go with it.
    public let insideCount: Int

    public var id: PageID { page.id }
  }

  public let items: [Item]

  public var isEmpty: Bool { items.isEmpty }

  public static func load(in reads: IndexReads) throws(FolioError) -> TrashList {
    let trashed = try reads.trashedStubs()
    guard !trashed.isEmpty else { return TrashList(items: []) }
    let ancestry = try PageAncestry(completing: trashed, in: reads)
    let expiries = try reads.expiries(of: trashed)
    let counts = try reads.countsInside(trashed.map(\.id))
    let items = trashed.compactMap { page in
      page.trashedAt.map { trashedAt in
        Item(
          page: page.summary, trashedAt: trashedAt, expiresAt: expiries[page.id], path: ancestry.path(of: page.id).map(\.summary),
          hasHome: ancestry.hasHome(page.id, restoring: [page.id]), insideCount: counts[page.id] ?? 0)
      }
    }
    return TrashList(items: items.sorted { $0.trashedAt == $1.trashedAt ? $0.id < $1.id : $0.trashedAt > $1.trashedAt })
  }

  /// `writtenAt` is the store's clock of the time the page keeps, which never runs behind what the device had seen. The latest counts: a time before the page was
  /// made, or before it was written, comes from a clock that was wrong.
  static func expiry(of page: PageStub, writtenAt: Int64?, days: Int) -> Int64? {
    guard let trashedAt = page.trashedAt else { return nil }
    let (expiry, isTooFar) = max(trashedAt, page.createdAt, writtenAt ?? 0).addingReportingOverflow(Int64(min(days, 100_000)) * 86_400_000)
    return isTooFar ? nil : expiry
  }
}

extension IndexReads {
  func trashedStubs() throws(FolioError) -> [PageStub] { try stubs("WHERE json_extract(page.members, '$.trashed') IS NOT NULL") }

  /// How many pages are inside each of the given ones, at any depth.
  func countsInside(_ pages: [PageID]) throws(FolioError) -> [PageID: Int] {
    let rows = try pagesInside(pages)
    let children = Dictionary(grouping: rows, by: \.container.parent)
    var counts = [PageID: Int]()
    for root in pages {
      var seen: Set<PageID> = [root]
      var stack = [root]
      while let next = stack.popLast() { for child in children[next] ?? [] where seen.insert(child.id).inserted { stack.append(child.id) } }
      counts[root] = seen.count - 1
    }
    return counts
  }
}
