import ShadowStore

/// Where a page was before it moved, with the block that showed it in its parent's body.
public struct PageOrigin: Sendable, Hashable {
  public let page: PageID
  let container: PageContainer
  let position: PagePosition
  let link: BlockPosition?
}

extension PageWrites {
  /// Read it before `move` and hand it to `putBack` for Undo. Pages inside another of them go along with it and are left out.
  public func origins(of pages: [PageID]) async throws(FolioError) -> [PageOrigin] {
    try await workspace.read { reads in
      let homes = Dictionary(grouping: try Self.outermost(pages, in: reads), by: \.container)
      return try homes.sorted { ContainerKey.text($0.key) < ContainerKey.text($1.key) }.flatMap { container, stubs in
        try Self.origins(of: Set(stubs.map(\.id)), in: container, reads)
      }
    }
  }

  /// Puts moved pages back where they were, and the blocks that went with them. Pages that are gone since are passed over.
  public func putBack(_ origins: [PageOrigin]) async throws(FolioError) {
    let moved = try await workspace.read { reads in
      Dictionary(try reads.stubs(of: origins.map(\.page)).map { ($0.id, $0.container) }) { first, _ in first }
    }
    for origin in origins {
      guard let container = moved[origin.page] else { continue }
      let link = container == origin.container ? nil : origin.link
      do throws(FolioError) {
        try await move([origin.page], to: origin.container, at: origin.position, linkedAt: link)
      } catch {
        guard link != nil, error.reason == .pageLocked else { throw error }
        // The old parent was locked since; the page itself can still go back.
        try await move([origin.page], to: origin.container, at: origin.position)
      }
    }
  }

  /// In list order, so that each page finds the one before it in place again.
  private static func origins(of pages: Set<PageID>, in container: PageContainer, _ reads: IndexReads) throws(FolioError) -> [PageOrigin] {
    let siblings = try reads.ranks(in: container).map(\.id)
    let order = siblings.indices.filter { pages.contains(siblings[$0]) }
    var links = [PageID: BlockPosition]()
    if case .page(let parent) = container {
      let tree = try reads.blocks(of: parent)
      links = try reads.pageLinks(to: pages, on: parent).compactMapValues { tree.position(of: $0.id) }
    }
    return order.enumerated().map { step, index in
      var link = links[siblings[index]]
      // Blocks that come back after this one are not there yet to be counted.
      let later = order[(step + 1)...].compactMap { links[siblings[$0]] }.count { $0.parent == link?.parent && $0.index < link?.index ?? 0 }
      link?.index -= later
      return PageOrigin(page: siblings[index], container: container, position: index == 0 ? .first : .after(siblings[index - 1]), link: link)
    }
  }
}
