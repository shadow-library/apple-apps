import ShadowStore

extension PageWrites {
  /// Moves pages, in the order given, with everything inside them, and returns the ones that moved. A page whose ancestor is moved too goes along inside it, and
  /// one that is gone is passed over. A page put into a database becomes a row, and a row taken out keeps its values for when it comes back.
  ///
  /// The block that showed a page in its old parent's body goes along to the end of the new parent's body, or away when the new place has no body, so a page is
  /// never shown as being in two places. Without such a block none is made. With `link` the page is shown at that position whether it was before or not. A locked
  /// parent's body is left as it is.
  @discardableResult
  public func move(_ pages: [PageID], to container: PageContainer, at position: PagePosition = .last, linkedAt link: BlockPosition? = nil) async throws(FolioError) -> [PageID] {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      let placement = try PagePlacement(container, in: reads)
      let moved = try Self.outermost(pages, in: reads)
      try Self.check(moved, movedTo: placement, in: reads)
      let ids = moved.map(\.id)
      if try link == nil && Self.isInPlace(ids, placement.container, position, in: reads) { return [] }
      let plan = try placement.plan(ids.count, at: position, leavingOut: Set(ids), in: reads)
      try PageRecord.shift(plan, in: &transaction)
      for (id, rank) in zip(ids, plan.inserted) { try PageRecord.edit(id, in: &transaction) { $0.place = PagePlace(placement.container, rank: rank) } }
      try Self.moveLinks(of: moved, to: placement, at: link, moment, in: reads, &transaction)
      return ids
    }
  }

  /// The pages that are there, each once, without those inside another of them.
  static func outermost(_ pages: [PageID], in reads: IndexReads) throws(FolioError) -> [PageStub] {
    let ancestry = try PageAncestry(of: pages, in: reads)
    var seen = Set<PageID>()
    let chosen = Set(pages)
    let present = pages.filter { seen.insert($0).inserted }.compactMap { ancestry.stubs[$0] }
    guard !present.isEmpty || pages.isEmpty else { throw .absent(pages[0].ref) }
    return present.filter { page in !ancestry.path(of: page.id).contains { chosen.contains($0.id) } }
  }

  private static func check(_ moved: [PageStub], movedTo placement: PagePlacement, in reads: IndexReads) throws(FolioError) {
    let ancestry = try PageAncestry(of: moved.map(\.id) + (placement.parent.map { [$0.id] } ?? []), in: reads)
    for page in moved {
      if page.container.isTemplate { throw .page(.templatePage, page.id) }
      if ancestry.standing(of: page.id).isTrashed { throw .page(.pageInTrash, page.id) }
      if let parent = placement.parent?.id, parent == page.id || ancestry.isInside(parent, page.id) { throw .page(.moveIntoItself, page.id) }
      guard page.container != placement.container else { continue }
      try placement.check(page.summary.variant, of: page.id)
      if page.summary.isLocked { throw .page(.pageLocked, page.id) }
    }
  }

  /// Whether the pages are where they are asked to go already, so that dropping one back writes nothing.
  private static func isInPlace(_ ids: [PageID], _ container: PageContainer, _ position: PagePosition, in reads: IndexReads) throws(FolioError) -> Bool {
    let current = try reads.ranks(in: container).map(\.id)
    let moved = Set(ids)
    var order = current.filter { !moved.contains($0) }
    guard order.count + ids.count == current.count else { return false }
    order.insert(contentsOf: ids, at: position.index(among: order))
    return order == current
  }

  private static func moveLinks(
    of moved: [PageStub], to placement: PagePlacement, at position: BlockPosition?, _ moment: EditMoment, in reads: IndexReads, _ transaction: inout WriteTransaction
  ) throws(FolioError) {
    var arriving = [PageID: Block]()
    let homes = Dictionary(grouping: moved.filter { $0.container != placement.container && !$0.container.isDatabase }, by: \.container.parent)
    for (parent, pages) in homes.sorted(by: { ($0.key?.text ?? "") < ($1.key?.text ?? "") }) {
      guard let parent, let old = try reads.page(parent), !old.isLocked else { continue }
      let links = try reads.pageLinks(to: pages.map(\.id), on: parent)
      guard !links.isEmpty else { continue }
      arriving.merge(links) { first, _ in first }
      try PageRecord.edit(parent, in: &transaction) { $0.touch(at: moment.millis) }
    }
    guard let target = try position == nil ? try? placement.body() : placement.body() else {
      for link in arriving.values.sorted(by: { $0.id < $1.id }) { try BlockRecord.remove(link.id, in: &transaction) }
      return
    }
    guard position != nil || !arriving.isEmpty else { return }
    let present = try reads.pageLinks(to: moved.map(\.id), on: target.id)
    let base = try reads.blocks(of: target.id)
    var edited = base
    var shown = [BlockID]()
    for page in moved {
      let old = arriving[page.id]
      if let own = present[page.id] {
        if let old { try BlockRecord.remove(old.id, in: &transaction) }
        shown.append(own.id)
      } else if let block = old ?? (position == nil ? nil : PageLinks.block(showing: page.id, variant: page.summary.variant, id: moment.newID())) {
        PageLinks.append(block, to: &edited)
        shown.append(block.id)
      }
    }
    if let position { edited.move(shown, to: PageLinks.open(position, in: edited)) }
    try BlockWrites.commit(edited, from: base, at: moment, in: &transaction)
  }
}
