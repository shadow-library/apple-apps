import ShadowCore
import ShadowStore

extension PageWrites {
  /// Copies a page with everything inside it, right after the original, and returns the copy. Links between the copied pages point into the copy, and a database
  /// brings its templates, their schedules paused. Every copied page counts as made now. The copy is no favourite and is not locked, and its versions begin anew.
  /// Where a block shows the original in its parent's body, one that shows the copy follows it.
  @discardableResult
  public func duplicate(_ page: PageID, suffix: String) async throws(FolioError) -> PageID {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      let original = try Self.original(page, in: reads)
      let placement = try Self.placementOfCopy(of: original, in: reads)
      let plan = try placement.plan(1, at: .after(page), in: reads)
      try PageRecord.shift(plan, in: &transaction)
      return try Self.copy(original, to: placement, plan.inserted[0], suffix, moment, in: reads, &transaction)
    }
  }

  /// Copies rows of one database in one write, each right after its own, and returns the copies in the same order.
  @discardableResult
  public func duplicateRows(_ rows: [PageID], of database: PageID, suffix: String) async throws(FolioError) -> [PageID] {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      let placement = try PagePlacement(.database(database), in: reads)
      let originals = try rows.map { row throws(FolioError) in try Self.original(row, in: reads) }
      if let other = originals.first(where: { $0.place.container != placement.container }) { throw FolioError(.databaseNotARow, "\(other.id) is not a row of \(database).") }
      let before = try reads.ranks(in: placement.container)
      // The index does not show a copy until the write is over, so the places of all of them are found first, each under an id that stands in for it.
      var ranks = before
      var copies = [PageID]()
      for row in rows {
        let index = PagePosition.after(row).index(among: ranks.map(\.id))
        let plan = RankPlan(inserting: 1, at: index, in: ranks)
        let shifted = Dictionary(uniqueKeysWithValues: plan.shifted.map { ($0.id, $0.rank) })
        for index in ranks.indices { if let rank = shifted[ranks[index].id] { ranks[index].rank = rank } }
        copies.append(moment.newID())
        ranks.insert((copies[copies.count - 1], plan.inserted[0]), at: index)
      }
      let places = Dictionary(ranks.map { ($0.id, $0.rank) }) { first, _ in first }
      for (id, rank) in before { if let place = places[id], place != rank { try PageRecord.edit(id, in: &transaction) { $0.place.rank = place } } }
      return try zip(originals, copies).map { original, copy throws(FolioError) in
        try Self.copy(original, to: placement, places[copy] ?? .first, suffix, moment, in: reads, &transaction)
      }
    }
  }

  private static func original(_ page: PageID, in reads: IndexReads) throws(FolioError) -> PageRecord {
    guard let original = try reads.page(page) else { throw FolioError.absent(page.ref) }
    guard !original.place.container.isTemplate else { throw FolioError.page(.templatePage, page) }
    guard try !PageAncestry(of: [page], in: reads).standing(of: page).isTrashed else { throw FolioError.page(.pageInTrash, page) }
    return original
  }

  private static func copy(
    _ original: PageRecord, to placement: PagePlacement, _ rank: Rank, _ suffix: String, _ moment: EditMoment, in reads: IndexReads,
    _ transaction: inout WriteTransaction
  ) throws(FolioError) -> PageID {
    var bundle = try reads.keepingLinks(in: reads.addingRowTemplates(to: reads.bundle(of: [original.id])))
    let ids = BundleIDs(of: bundle) { (moment.newID() as PageID).uuid }
    bundle = bundle.renamed(ids)
    for id in bundle.pages.keys {
      guard var copy = bundle.pages[id]?.page.copy(id: id, createdAt: moment.millis) else { continue }
      copy.favorite = nil
      copy.trashedAt = nil
      bundle.pages[id]?.page = copy
    }
    for index in bundle.templates.indices { bundle.templates[index].recurrence?.isPaused = true }
    let id = ids(original.id)
    bundle.pages[id]?.page.place = PagePlace(placement.container, rank: rank)
    bundle.pages[id]?.page.isLocked = false
    if !original.title.isEmpty { bundle.pages[id]?.page.title = PageTitle.oneLine(original.title + suffix) }
    let sides = try reads.twoWayRelations(of: placement.container)
    for near in sides.near { bundle.pages[id]?.cells[near.id] = nil }
    try BundleWriter.write(bundle, at: moment, in: &transaction)
    for near in sides.far { try linkRow(id, like: original.id, through: near, in: reads, &transaction) }
    try linkCopy(id, of: original, ids, on: placement.parent, moment, in: reads, &transaction)
    return id
  }

  /// The links a row shows from the far side of a two-way relation are in the cells of the rows it is linked to, so those get the copy too, but for a locked one.
  private static func linkRow(_ copy: PageID, like original: PageID, through near: PropertyRecord, in reads: IndexReads, _ transaction: inout WriteTransaction) throws(FolioError) {
    for row in try reads.rows(linking: original, through: near) where row != original {
      guard try reads.page(row)?.isLocked == false else { continue }
      // Another copy of the same write may have been added, which the index does not show yet.
      let cell = FolioKey.cell(row: row, near.id)
      guard case .relation(var pages)? = try CellRecord.read(cell, in: transaction).entry?.record.value, !pages.contains(copy) else { continue }
      pages.insert(copy, at: pages.firstIndex(of: original).map { $0 + 1 } ?? pages.endIndex)
      try CellRecord(row: row, property: near.id, value: .relation(pages)).save(in: &transaction)
    }
  }

  /// A page whose parent is gone is shown at the top, so its copy goes there too.
  private static func placementOfCopy(of original: PageRecord, in reads: IndexReads) throws(FolioError) -> PagePlacement {
    do throws(FolioError) {
      return try PagePlacement(original.place.container, in: reads)
    } catch {
      guard error.reason == .targetAbsent else { throw error }
      return try PagePlacement(.workspace, in: reads)
    }
  }

  private static func linkCopy(
    _ copy: PageID, of original: PageRecord, _ ids: BundleIDs, on parent: PageRecord?, _ moment: EditMoment, in reads: IndexReads, _ transaction: inout WriteTransaction
  ) throws(FolioError) {
    guard let parent, parent.variant == .page, !parent.isLocked, let link = try reads.pageLinks(to: [original.id], on: parent.id)[original.id] else { return }
    let base = try reads.blocks(of: parent.id)
    guard let position = base.position(of: link.id) else { return }
    var edited = base
    var block = link.copy(id: moment.newID())
    block.attributes.page = copy
    if let view = link.attributes.view { block.attributes.view = ids(view) }
    edited.insert([BlockBranch(block)], at: BlockPosition(parent: position.parent, index: position.index + 1))
    try BlockWrites.commit(edited, from: base, at: moment, in: &transaction)
  }
}
