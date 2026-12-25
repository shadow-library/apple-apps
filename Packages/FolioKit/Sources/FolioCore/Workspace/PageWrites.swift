import ShadowCore
import ShadowStore

/// Everything the owner does to pages, folders and databases as a whole. Each call is one write. A locked page keeps its title, icon, cover, summary, body and
/// place until it is unlocked; it can still be put in the trash, tagged, made a favourite and given another font.
public struct PageWrites: Sendable {
  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Makes a page. With `link`, a block that shows it goes into the body of the page it is made in, in the same write.
  @discardableResult
  public func createPage(
    _ draft: PageDraft = PageDraft(), in container: PageContainer = .workspace, at position: PagePosition = .last, linkedAt link: BlockPosition? = nil
  ) async throws(FolioError) -> CreatedPage {
    try await workspace.write { moment, transaction in
      let id: PageID = moment.newID()
      let page = PageRecord(
        id: id, createdAt: moment.millis, title: PageTitle.oneLine(draft.title), icon: draft.icon, cover: draft.cover, place: PagePlace(.workspace, rank: .first),
        summary: draft.summary, layout: draft.layout)
      return try Self.create(PageContent(page, blocks: BlockTree(id, draft.blocks)), in: container, at: position, linkedAt: link, moment, &transaction)
    }
  }

  @discardableResult
  public func createFolder(titled title: String, icon: PageIcon? = nil, in container: PageContainer = .workspace, at position: PagePosition = .last) async throws(FolioError)
    -> PageID
  {
    try await workspace.write { moment, transaction in
      let page = PageRecord(
        id: moment.newID(), variant: .folder, createdAt: moment.millis, title: PageTitle.oneLine(title), icon: icon, place: PagePlace(.workspace, rank: .first))
      return try Self.create(PageContent(page), in: container, at: position, linkedAt: nil, moment, &transaction).page
    }
  }

  /// Makes a database with one table view. With `inline`, a block that shows it goes into the body of the page it is made in.
  @discardableResult
  public func createDatabase(
    _ draft: DatabaseDraft = DatabaseDraft(), in container: PageContainer = .workspace, at position: PagePosition = .last, inlineAt inline: BlockPosition? = nil
  ) async throws(FolioError) -> CreatedPage {
    try await workspace.write { moment, transaction in
      let id: PageID = moment.newID()
      let page = PageRecord(
        id: id, variant: .database, createdAt: moment.millis, title: PageTitle.oneLine(draft.title), icon: draft.icon, place: PagePlace(.workspace, rank: .first),
        summary: draft.summary)
      return try Self.create(PageContent(page, database: draft.content(of: id, at: moment)), in: container, at: position, linkedAt: inline, moment, &transaction)
    }
  }

  /// Makes a row. A value for a property the database does not have, or that is worked out, is left out, so that a row is never lost to a column just deleted.
  @discardableResult
  public func createRow(
    in database: PageID, titled title: String = "", cells: [PropertyID: CellValue] = [:], at position: PagePosition = .last
  ) async throws(FolioError) -> PageID {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      guard let parent = try reads.page(database) else { throw FolioError.page(.targetAbsent, database) }
      guard parent.variant == .database else { throw FolioError.page(.notADatabase, database) }
      var kept = [PropertyID: CellValue]()
      if !cells.isEmpty {
        for property in try reads.properties(of: database) where !(property.type.known?.isComputed ?? false) {
          if let value = cells[property.id], !value.isEmpty { kept[property.id] = value }
        }
      }
      let page = PageRecord(id: moment.newID(), createdAt: moment.millis, title: PageTitle.oneLine(title), place: PagePlace(.workspace, rank: .first))
      return try Self.create(PageContent(page, cells: kept), in: .database(database), at: position, linkedAt: nil, moment, &transaction).page
    }
  }

  public func rename(_ page: PageID, to title: String) async throws(FolioError) { try await edit(page) { $0.title = PageTitle.oneLine(title) } }
  /// Takes the place of whatever is there, one only a newer build knows included.
  public func setIcon(_ icon: PageIcon?, of page: PageID) async throws(FolioError) { try await setIcon(Kept(icon), of: page) }
  public func setCover(_ cover: PageCover?, of page: PageID) async throws(FolioError) { try await setCover(Kept(cover), of: page) }
  /// Puts back one that was there before, however much of it this build can read.
  public func setIcon(_ icon: Kept<PageIcon>, of page: PageID) async throws(FolioError) { try await edit(page) { $0.keptIcon = icon } }
  public func setCover(_ cover: Kept<PageCover>, of page: PageID) async throws(FolioError) { try await edit(page) { $0.keptCover = cover } }
  public func setSummary(_ summary: String, of page: PageID) async throws(FolioError) { try await edit(page) { $0.summary = summary } }

  /// Changes how a page looks, which a locked page allows.
  public func setLayout(of page: PageID, _ change: @Sendable (inout PageLayout) -> Void) async throws(FolioError) {
    try await workspace.write { _, transaction in _ = try PageRecord.edit(page, in: &transaction) { change(&$0.layout) } }
  }

  public func setLocked(_ isLocked: Bool, _ page: PageID) async throws(FolioError) {
    try await workspace.write { _, transaction in _ = try PageRecord.edit(page, in: &transaction) { $0.isLocked = isLocked } }
  }

  /// Throws `pageLocked` for a locked page. Whatever writes a page's blocks for the owner asks this first; a sync and a restore do not.
  public static func requireUnlocked(_ page: PageID, in transaction: borrowing WriteTransaction) throws(FolioError) {
    guard try !PageRecord.present(page, in: transaction).isLocked else { throw .page(.pageLocked, page) }
  }

  private func edit(_ page: PageID, _ change: @Sendable (inout PageRecord) -> Void) async throws(FolioError) {
    try await workspace.write { moment, transaction in
      try Self.requireUnlocked(page, in: transaction)
      _ = try PageRecord.edit(page, in: &transaction) { record in
        let before = record
        change(&record)
        if record != before { record.touch(at: moment.millis) }
      }
    }
  }

  private static func create(
    _ content: PageContent, in container: PageContainer, at position: PagePosition, linkedAt link: BlockPosition?, _ moment: EditMoment, _ transaction: inout WriteTransaction
  ) throws(FolioError) -> CreatedPage {
    let reads = IndexReads(transaction)
    let placement = try PagePlacement(container, in: reads)
    let id = content.page.id
    try placement.check(content.page.variant, of: id)
    let body = link == nil ? nil : try placement.body()
    let plan = try placement.plan(1, at: position, in: reads)
    var content = content
    content.page.place = PagePlace(placement.container, rank: plan.inserted[0])
    try PageRecord.shift(plan, in: &transaction)
    try BundleWriter.write(ContentBundle(roots: [id], pages: [id: content]), at: moment, in: &transaction)
    let view = content.database?.views.first?.id
    guard let link, let body else { return CreatedPage(page: id, link: nil, view: view) }
    let base = try reads.blocks(of: body.id)
    var edited = base
    let block = PageLinks.block(showing: id, variant: content.page.variant, view: view, id: moment.newID())
    edited.insert([BlockBranch(block)], at: PageLinks.open(link, in: edited))
    try BlockWrites.commit(edited, from: base, at: moment, in: &transaction)
    return CreatedPage(page: id, link: block.id, view: view)
  }
}
