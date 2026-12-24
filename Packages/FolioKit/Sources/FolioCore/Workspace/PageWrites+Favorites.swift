import ShadowStore

extension PageWrites {
  /// Puts pages among the favourites, or moves them there. Positions count among the favourites.
  public func addFavorites(_ pages: [PageID], at position: PagePosition = .last) async throws(FolioError) {
    try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      var seen = Set<PageID>()
      let present = Set(try reads.stubs(of: pages).map(\.id))
      let added = pages.filter { present.contains($0) && seen.insert($0).inserted }
      guard !added.isEmpty || pages.isEmpty else { throw FolioError.absent(pages[0].ref) }
      let current = try reads.favorites()
      let others = current.filter { !seen.contains($0.id) }
      let index = position.index(among: others.map(\.id))
      var order = others.map(\.id)
      order.insert(contentsOf: added, at: index)
      guard order != current.map(\.id) else { return }
      let plan = RankPlan(inserting: added.count, at: index, in: others)
      let ranks = Array(zip(added, plan.inserted)) + plan.shifted.map { ($0.id, $0.rank) }
      for (id, rank) in ranks { try PageRecord.edit(id, in: &transaction) { $0.favorite = rank } }
    }
  }

  public func removeFavorites(_ pages: [PageID]) async throws(FolioError) {
    try await workspace.write { _, transaction in
      for page in try IndexReads(transaction).stubs(of: pages) where page.favorite != nil { try PageRecord.edit(page.id, in: &transaction) { $0.favorite = nil } }
    }
  }
}

extension IndexReads {
  /// Every favourite in its order, those in the trash too.
  func favorites() throws(FolioError) -> [(id: PageID, rank: Rank)] {
    try stubs("WHERE json_extract(page.members, '$.favorite') IS NOT NULL").compactMap { page in page.favorite.map { (page.id, $0) } }
      .sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }
  }
}
