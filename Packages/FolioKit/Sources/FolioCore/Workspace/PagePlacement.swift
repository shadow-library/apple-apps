import GRDB
import ShadowStore

/// A place among the pages of a container. A page that is not there any more counts as the end.
public enum PagePosition: Sendable, Hashable {
  case first
  case last
  case before(PageID)
  case after(PageID)
}

/// Where pages are about to go, as the store has it when the write begins.
struct PagePlacement {
  /// Names a database as such, however the caller named it.
  let container: PageContainer
  /// The page, folder or database that holds them; nil for the workspace.
  let parent: PageRecord?

  init(_ container: PageContainer, in reads: IndexReads) throws(FolioError) {
    guard !container.isTemplate else { throw FolioError(.templatePage, "Only a template's own writer puts a page into it.") }
    guard let id = container.parent else {
      self.container = container
      parent = nil
      return
    }
    guard let page = try reads.page(id) else { throw .page(.targetAbsent, id) }
    guard try !PageAncestry(of: [id], in: reads).standing(of: id).isTrashed else { throw .page(.targetInTrash, id) }
    self.container =
      switch page.variant.known {
      case .database: .database(id)
      case .page, .folder: .page(id)
      case nil: container
      }
    parent = page
  }

  func check(_ variant: StoredChoice<PageVariant>, of id: PageID) throws(FolioError) {
    if variant == .folder, let parent, parent.variant != .folder { throw .page(.folderPlace, id) }
    if container.isDatabase, variant != .page { throw .page(.rowVariant, id) }
  }

  /// The page, if blocks can be put into it.
  func body() throws(FolioError) -> PageRecord {
    guard let parent, parent.variant == .page else { throw FolioError(.noBody, "Only a page has a body to put a link into.") }
    guard !parent.isLocked else { throw .page(.pageLocked, parent.id) }
    return parent
  }

  /// Ranks for `count` pages at a position, leaving `moved` out of the list they are put into.
  func plan(_ count: Int, at position: PagePosition, leavingOut moved: Set<PageID> = [], in reads: IndexReads) throws(FolioError) -> RankPlan<PageID> {
    if case .last = position, let last = try reads.lastRank(in: container, leavingOut: moved), Rank.between(last.rank, nil, count: count) != nil {
      return RankPlan(inserting: count, at: 1, in: [last])
    }
    let siblings = try reads.ranks(in: container).filter { !moved.contains($0.id) }
    return RankPlan(inserting: count, at: position.index(among: siblings.map(\.id)), in: siblings)
  }
}

extension PagePosition {
  func index(among ids: [PageID]) -> Int {
    switch self {
    case .first: 0
    case .last: ids.count
    case .before(let id): ids.firstIndex(of: id) ?? ids.count
    case .after(let id): ids.firstIndex(of: id).map { $0 + 1 } ?? ids.count
    }
  }
}

extension IndexReads {
  /// The pages of a container with their ranks, trashed ones included, in list order.
  func ranks(in container: PageContainer) throws(FolioError) -> [(id: PageID, rank: Rank)] {
    try ranks("WHERE owner = ? ORDER BY parent, rank, key", [ContainerKey.text(container)])
  }

  fileprivate func lastRank(in container: PageContainer, leavingOut moved: Set<PageID>) throws(FolioError) -> (id: PageID, rank: Rank)? {
    try ranks(
      "WHERE owner = ? AND key NOT IN (SELECT value FROM json_each(?)) ORDER BY parent DESC, rank DESC, key DESC LIMIT 1", [ContainerKey.text(container), KeyList.text(moved)]
    ).first
  }

  private func ranks(_ clause: String, _ arguments: StatementArguments) throws(FolioError) -> [(id: PageID, rank: Rank)] {
    try run { database in
      try Row.fetchAll(database, sql: "SELECT key, rank FROM \(Self.pageTable) \(clause)", arguments: arguments).compactMap { row in
        guard let id = PageID(row[0] as String), let rank = Rank(row[1]) else { return nil }
        return (id, rank)
      }
    }
  }
}

extension PageRecord {
  /// Gives the pages after an insertion the ranks that make room for it.
  static func shift(_ plan: RankPlan<PageID>, in transaction: inout WriteTransaction) throws(FolioError) {
    for (id, rank) in plan.shifted { try edit(id, in: &transaction) { $0.place.rank = rank } }
  }
}
