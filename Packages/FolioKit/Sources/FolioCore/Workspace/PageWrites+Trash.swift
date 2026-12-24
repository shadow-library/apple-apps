import Foundation
import ShadowStore

/// What came back from the trash.
public struct RestoredPages: Sendable, Hashable {
  public let pages: [PageID]
  /// Those put at the top of the workspace because the page they were in is gone or still in the trash.
  public let movedToTop: [PageID]
}

public struct DeletedPages: Sendable, Hashable {
  public var pages = 0
  /// Every record that went with them.
  public var records = 0
}

extension PageWrites {
  /// Puts pages in the trash with everything inside them and returns those that went, for taking it back with `restore`. Blocks and relations that point to them
  /// stay and show them as being in the trash.
  @discardableResult
  public func trash(_ pages: [PageID]) async throws(FolioError) -> [PageID] {
    try await workspace.write { moment, transaction in try Self.trash(pages, at: moment, in: &transaction) }
  }

  /// The same for pages that hold nothing but the given ones. One that something else was put into, or that is gone, is passed over, and so is all that is in it.
  @discardableResult
  public func trash(_ pages: [PageID], holdingOnly known: Set<PageID>) async throws(FolioError) -> [PageID] {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      var chosen = [PageID]()
      for page in pages {
        let inside = try reads.everyPage(inside: [page])
        if !inside.isEmpty, inside.isSubset(of: known) { chosen.append(page) }
      }
      return try Self.trash(chosen, at: moment, in: &transaction)
    }
  }

  private static func trash(_ pages: [PageID], at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> [PageID] {
    let reads = IndexReads(transaction)
    let ancestry = try PageAncestry(of: pages, in: reads)
    let trashed = try outermost(pages, in: reads).filter { !ancestry.standing(of: $0.id).isTrashed }
    if let page = trashed.first(where: \.container.isTemplate) { throw FolioError.page(.templatePage, page.id) }
    for page in trashed { try PageRecord.edit(page.id, in: &transaction) { $0.trashedAt = moment.millis } }
    return trashed.map(\.id)
  }

  /// Takes pages out of the trash, back to where they were. One whose parent is gone, or is still in the trash, goes to the end of the workspace's top level; a row
  /// becomes a page there and keeps its values.
  @discardableResult
  public func restore(_ pages: [PageID]) async throws(FolioError) -> RestoredPages {
    try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      let ancestry = try PageAncestry(of: pages, in: reads)
      var seen = Set<PageID>()
      let found = pages.filter { seen.insert($0).inserted && ancestry.standing(of: $0).isTrashed }
      let homeless = found.filter { ancestry.home(of: $0, restoring: seen) != .itsPlace }
      let plan = try PagePlacement(.workspace, in: reads).plan(homeless.count, at: .last, leavingOut: Set(homeless), in: reads)
      try PageRecord.shift(plan, in: &transaction)
      let ranks = Dictionary(uniqueKeysWithValues: zip(homeless, plan.inserted))
      for id in found {
        try PageRecord.edit(id, in: &transaction) { page in
          page.trashedAt = nil
          if let rank = ranks[id] { page.place.move(to: .workspace, rank: rank) }
        }
      }
      return RestoredPages(pages: found, movedToTop: homeless)
    }
  }

  /// Deletes pages in the trash for good, on every device: the pages, everything inside them, and what was removed from them before. Files nothing else names are
  /// let go later. It goes on over many writes; one that is stopped in the middle leaves the page in the trash, and calling it again deletes the rest.
  @discardableResult
  public func deleteForever(_ pages: [PageID]) async throws(FolioError) -> DeletedPages {
    try await workspace.read { reads in
      let ancestry = try PageAncestry(of: pages, in: reads)
      if let page = pages.first(where: { ancestry.stubs[$0] != nil && !ancestry.standing(of: $0).isTrashed }) { throw FolioError.page(.pageNotInTrash, page) }
    }
    return try await purge(pages)
  }

  @discardableResult
  public func emptyTrash() async throws(FolioError) -> DeletedPages {
    try await purge(try await workspace.read { try $0.trashedStubs().map(\.id) })
  }

  /// Deletes what has been in the trash longer than the workspace keeps it. Call it now and then, in a workspace that syncs only once what other devices did is
  /// here; it does nothing when the owner empties the trash by hand.
  @discardableResult
  public func expireTrash(by clock: ExpiryClock = .device) async throws(FolioError) -> DeletedPages {
    let now = workspace.moment().millis
    let expired = try await workspace.read { reads in try reads.expiries(of: try reads.trashedStubs()).filter { $0.value <= now }.map(\.key.text) }
    return try await purge(try await TrashExpiry(kind: .page, clock: clock).ripe(expired, in: workspace).compactMap { PageID($0) })
  }

  private func purge(_ pages: [PageID]) async throws(FolioError) -> DeletedPages {
    var deleted = DeletedPages()
    guard !pages.isEmpty else { return deleted }
    let purges = try await workspace.read { reads in
      let ancestry = try PageAncestry(of: pages, in: reads)
      let chosen = Set(pages)
      return try chosen.filter { id in ancestry.standing(of: id).isTrashed && !chosen.contains { $0 != id && ancestry.isInside(id, $0) } }.sorted()
        .map { try PagePurge($0, in: reads) }
    }
    for purge in purges { try await run(purge, &deleted) }
    return deleted
  }

  private func run(_ purge: PagePurge, _ deleted: inout DeletedPages) async throws(FolioError) {
    var rest = purge.pages[...]
    while !rest.isEmpty {
      let batch = rest.prefix(PagePurge.pagesPerWrite)
      let step = try await workspace.write { _, transaction in try purge.step(batch, in: &transaction) }
      guard let step else { return }
      deleted.records += step.records
      deleted.pages += step.pages
      if step.isDone { rest = rest.dropFirst(batch.count) }
    }
  }
}

extension PageAncestry {
  /// Where a page goes once the chosen pages are out of the trash.
  func home(of id: PageID, restoring chosen: Set<PageID>) -> TrashList.Home {
    guard let parent = stubs[id]?.container.parent else { return .itsPlace }
    var next: PageID? = parent
    while let current = next {
      guard let stub = stubs[current] else { return .top }
      if chosen.contains(current) { return .itsPlace }
      if stub.trashedAt != nil { return .topWhileParentIsTrashed }
      next = self.parent(of: current)
    }
    return .itsPlace
  }
}
