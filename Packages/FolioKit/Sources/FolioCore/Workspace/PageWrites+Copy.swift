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
      guard let original = try reads.page(page) else { throw FolioError.absent(page.ref) }
      guard !original.place.container.isTemplate else { throw FolioError.page(.templatePage, page) }
      guard try !PageAncestry(of: [page], in: reads).standing(of: page).isTrashed else { throw FolioError.page(.pageInTrash, page) }
      let placement = try Self.placementOfCopy(of: original, in: reads)
      var bundle = try reads.addingOwnTemplates(to: try reads.bundle(of: [page]))
      let ids = BundleIDs(of: bundle) { (moment.newID() as PageID).uuid }
      bundle = bundle.renamed(ids)
      for id in bundle.pages.keys {
        guard var copy = bundle.pages[id]?.page.copy(id: id, createdAt: moment.millis) else { continue }
        copy.favorite = nil
        copy.trashedAt = nil
        copy.layout = copy.layout.renamed(ids)
        bundle.pages[id]?.page = copy
      }
      for index in bundle.templates.indices { bundle.templates[index].recurrence?.isPaused = true }
      let id = ids(page)
      let plan = try placement.plan(1, at: .after(page), in: reads)
      bundle.pages[id]?.page.place = PagePlace(placement.container, rank: plan.inserted[0])
      bundle.pages[id]?.page.isLocked = false
      if !original.title.isEmpty { bundle.pages[id]?.page.title = PageTitle.oneLine(original.title + suffix) }
      try PageRecord.shift(plan, in: &transaction)
      try BundleWriter.write(bundle, at: moment, in: &transaction)
      try Self.linkCopy(id, of: original, ids, on: placement.parent, moment, in: reads, &transaction)
      return id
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

extension IndexReads {
  /// The bundle with the templates its databases make rows from, and their content.
  func addingOwnTemplates(to bundle: ContentBundle) throws(FolioError) -> ContentBundle {
    var bundle = bundle
    var databases = bundle.pages.values.filter { $0.database != nil }.map(\.page.id).sorted()
    while let database = databases.popLast() {
      for template in try records(TemplateRecord.self, owner: database.text) where bundle.pages[template.root] == nil {
        guard try page(template.root) != nil else { continue }
        let content = try self.bundle(of: [template.root])
        databases += content.pages.values.filter { $0.database != nil && bundle.pages[$0.page.id] == nil }.map(\.page.id)
        bundle.pages.merge(content.pages) { first, _ in first }
        bundle.tags.merge(content.tags) { first, _ in first }
        bundle.templates.append(template)
      }
    }
    return bundle
  }
}

extension PageLayout {
  /// A database's layout may name its template for new rows.
  func renamed(_ ids: BundleIDs) -> PageLayout {
    var copy = self
    copy.members = members.mapValues { value in value.stringValue.flatMap { TemplateID($0) }.map { .string(ids($0).text) } ?? value }
    return copy
  }
}
