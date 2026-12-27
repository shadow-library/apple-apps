import ShadowCore

/// Every page, folder and database of the owner as the sidebar shows them, without rows, trash and templates. A page whose parent is gone, or that a loop of moves
/// cut off, is at the end of the top level, on every device the same one.
public struct SidebarTree: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.page]

  /// A line of the sidebar for a given set of open pages.
  public struct Line: Sendable, Hashable, Identifiable {
    public let page: PageSummary
    /// 0 at the top.
    public let depth: Int
    public let hasChildren: Bool
    public let isOpen: Bool

    public var id: PageID { page.id }
  }

  /// Pages the owner marked, in their own order. Rows can be among them.
  public let favorites: [PageSummary]
  private let pages: [PageID: PageSummary]
  private let children: [PageID?: [PageID]]
  private let parents: [PageID: PageID]

  public static func load(in reads: IndexReads) throws(FolioError) -> SidebarTree {
    let stubs = try reads.stubs(
      """
      WHERE page.owner NOT GLOB 'database:*' OR json_extract(page.members, '$.favorite') IS NOT NULL
        OR NOT EXISTS (SELECT 1 FROM \(IndexReads.pageTable) AS home WHERE home.key = substr(page.owner, 10))
      """)
    return SidebarTree(try PageAncestry(completing: stubs, in: reads))
  }

  init(_ ancestry: PageAncestry) {
    let live = ancestry.stubs.values.filter { ancestry.isLive($0.id) }
    let listed = live.filter { !$0.container.isDatabase || ancestry.tops.contains($0.id) }
    var groups = Dictionary(grouping: listed) { ancestry.parent(of: $0.id) }.mapValues { $0.sorted(by: PageStub.inOrder).map(\.id) }
    let top = groups[nil] ?? []
    groups[nil] = top.filter { !ancestry.tops.contains($0) } + top.filter(ancestry.tops.contains)
    // Pages inside a row have it as their parent and are reached through it alone.
    var reached = [PageID: PageSummary]()
    var above = [PageID: PageID]()
    var stack = groups[nil] ?? []
    while let id = stack.popLast() {
      reached[id] = ancestry.stubs[id]?.summary
      for child in groups[id] ?? [] {
        above[child] = id
        stack.append(child)
      }
    }
    pages = reached
    parents = above
    children = groups.filter { $0.key.map { reached[$0] != nil } ?? true }
    favorites = live.compactMap { page in page.favorite.map { (page.summary, $0) } }.sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }.map(\.0)
  }

  public var isEmpty: Bool { pages.isEmpty }
  public var count: Int { pages.count }
  public var roots: [PageSummary] { children(of: nil) }

  public subscript(id: PageID) -> PageSummary? { pages[id] }
  public func children(of id: PageID?) -> [PageSummary] { (children[id] ?? []).compactMap { pages[$0] } }
  public func hasChildren(_ id: PageID) -> Bool { !(children[id] ?? []).isEmpty }

  /// The pages to open so that a page can be seen, outermost first.
  public func ancestors(of id: PageID) -> [PageID] {
    var path = [PageID]()
    var next = parents[id]
    while let current = next {
      path.append(current)
      next = parents[current]
    }
    return path.reversed()
  }

  /// The lines to show, top to bottom, when these pages are open.
  public func lines(open: Set<PageID>) -> [Line] {
    var lines = [Line]()
    var stack = (children[nil] ?? []).reversed().map { (id: $0, depth: 0) }
    while let (id, depth) = stack.popLast() {
      guard let page = pages[id] else { continue }
      let isOpen = open.contains(id) && hasChildren(id)
      lines.append(Line(page: page, depth: depth, hasChildren: hasChildren(id), isOpen: isOpen))
      if isOpen { stack += (children[id] ?? []).reversed().map { (id: $0, depth: depth + 1) } }
    }
    return lines
  }

  /// Whether `PageWrites.move` takes these pages into a page, or to the top for nil, so that a drop is offered only where it works. A locked page is only
  /// put in order where it is. Rows and what is inside them are not in the tree; the move itself has the last word.
  public func accepts(_ moved: [PageID], into target: PageID?) -> Bool {
    guard moved.allSatisfy({ pages[$0]?.isLocked != true || parents[$0] == target }) else { return false }
    guard let target else { return true }
    guard let page = pages[target] else { return false }
    let path = Set(ancestors(of: target) + [target])
    return moved.allSatisfy { id in
      guard !path.contains(id) else { return false }
      switch pages[id]?.variant.known {
      case .folder: return page.variant == .folder
      case .database: return page.variant != .database
      default: return true
      }
    }
  }
}
