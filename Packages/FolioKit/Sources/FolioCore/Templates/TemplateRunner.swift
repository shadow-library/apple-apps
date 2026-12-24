import Foundation
import ShadowCore
import ShadowStore

/// Makes pages, rows and blocks from templates.
public struct TemplateRunner: Sendable {
  private let workspace: FolioWorkspace
  private let language: TemplateLanguage

  public init(_ workspace: FolioWorkspace, language: TemplateLanguage) {
    self.workspace = workspace
    self.language = language
  }

  /// What `{{…}}` means when the template is used there now, for the form's defaults and a preview.
  public func context(in container: PageContainer = .workspace) async throws(FolioError) -> TemplateContext {
    let (moment, language) = (workspace.moment(), language)
    return try await workspace.read { reads in TemplateContext(at: moment, language: language, parentTitle: try container.parent.flatMap { try reads.page($0)?.title } ?? "") }
  }

  /// What `create` would make, under ids of its own; nothing is written. Missing answers are left empty instead of refused.
  public func preview(_ template: TemplateID, answers: FormAnswers = FormAnswers(), in container: PageContainer = .workspace) async throws(FolioError) -> ContentBundle {
    let (moment, language) = (workspace.moment(), language)
    return try await workspace.read { reads in
      let content = try TemplateContent.load(template, in: reads)
      return try Self.make(content, answers: answers, checked: false, in: container, context: TemplateContext(at: moment, language: language), reads) { _ in moment.newUUID() }
    }
  }

  /// Makes a page at the end of a container, or a row of a database, and returns its id. `cells` are values the row has to have whatever the template says, such
  /// as the board column it is added to.
  @discardableResult
  public func create(
    _ template: TemplateID, answers: FormAnswers = FormAnswers(), in container: PageContainer = .workspace, cells: [PropertyID: CellValue] = [:]
  ) async throws(FolioError) -> PageID {
    let language = language
    return try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      let content = try TemplateContent.load(template, in: reads)
      let context = TemplateContext(at: moment, language: language)
      let bundle = try Self.make(content, answers: answers, in: container, cells: cells, context: context, reads) { _ in moment.newUUID() }
      try BundleWriter.write(bundle, into: container, at: moment, in: &transaction)
      guard let page = bundle.roots.first else { throw FolioError.templateContentAbsent(template) }
      return page
    }
  }

  /// Puts a copy of a reusable block, or the blocks of a page template, into a page after a block or at its end. Returns the blocks put there.
  @discardableResult
  public func insert(_ template: TemplateID, answers: FormAnswers = FormAnswers(), into page: PageID, after block: BlockID? = nil) async throws(FolioError) -> [BlockID] {
    let language = language
    return try await workspace.write { moment, transaction in
      let branches = try Self.branches(of: template, answers: answers, for: page, language: language, at: moment, in: &transaction)
      return try PageBlocks.insert(branches, into: page, after: block, at: moment, in: &transaction)
    }
  }

  /// The same copy, handed to an editor that puts it into the page itself as one step that can be undone. Pages and databases the blocks show are written into the
  /// page first.
  public func blocks(of template: TemplateID, answers: FormAnswers = FormAnswers(), for page: PageID) async throws(FolioError) -> [BlockBranch] {
    let language = language
    return try await workspace.write { moment, transaction in
      try Self.branches(of: template, answers: answers, for: page, language: language, at: moment, in: &transaction)
    }
  }

  /// The pages, not written, with the first one in its container. The parent's title is filled into `context` here.
  static func make(
    _ content: TemplateContent, answers: FormAnswers, checked: Bool = true, in container: PageContainer, cells: [PropertyID: CellValue] = [:], context: TemplateContext,
    _ reads: IndexReads, id: (UUID) -> UUID
  ) throws(FolioError) -> ContentBundle {
    let template = content.template
    guard let variant = template.variant.known else { throw .templateUnsupported(template.id) }
    guard variant != .block else { throw .templateWrongVariant(template, for: "making a page") }
    var context = context
    context.parentTitle = try parentTitle(in: container, for: content, reads)
    if checked, let problem = TemplateForm.problems(with: answers, for: template.form, in: context).first { throw .formProblem(problem) }
    var bundle = TemplateEngine.instantiate(content, answers: answers, in: context, id: id)
    guard let root = bundle.roots.first, var page = bundle.pages[root] else { throw .templateContentAbsent(template.id) }
    page.page.place = PagePlace(container, rank: .first)
    if case .database(let database) = container {
      if template.database != database { page.cells = [:] }
      page.cells.merge(cells) { $1 }
    } else {
      page.cells = [:]
    }
    bundle.pages[root] = page
    return bundle
  }

  /// The container's title, once it is known to take what the template makes.
  private static func parentTitle(in container: PageContainer, for content: TemplateContent, _ reads: IndexReads) throws(FolioError) -> String {
    switch container {
    case .workspace: return ""
    case .template: throw .templateWrongPlace("A template has one page of its own and takes no other.")
    case .page(let id):
      let page = try PageBlocks.present(id, reads)
      guard page.variant != .database else { throw .templateWrongPlace("Database \(id) holds rows, not subpages.") }
      return page.title
    case .database(let id):
      let page = try PageBlocks.present(id, reads)
      guard page.variant == .database else { throw .templateWrongPlace("Page \(id) is no database.") }
      guard content.bundle.pages[content.template.root]?.page.variant.known == .page else { throw .templateWrongPlace("Only a page can be a row.") }
      return page.title
    }
  }

  /// The template's blocks as new ones for `page`. The template's page stands for `page` in every link, and pages inside it are written as pages of `page`.
  private static func branches(
    of id: TemplateID, answers: FormAnswers, for page: PageID, language: TemplateLanguage, at moment: EditMoment, in transaction: inout WriteTransaction
  ) throws(FolioError) -> [BlockBranch] {
    let reads = IndexReads(transaction)
    let content = try TemplateContent.load(id, in: reads)
    let (template, root) = (content.template, content.template.root)
    guard let variant = template.variant.known else { throw .templateUnsupported(id) }
    guard variant != .database, content.bundle.pages[root]?.page.variant.known == .page else { throw .templateWrongVariant(template, for: "blocks") }
    let target = try PageBlocks.editable(page, reads)
    var context = TemplateContext(
      at: moment, language: language, parentTitle: try target.place.container.parent.flatMap { parent throws(FolioError) in try reads.page(parent)?.title } ?? "")
    if let problem = TemplateForm.problems(with: answers, for: template.form, in: context).first { throw .formProblem(problem) }
    let takesTitle = variant == .page && target.title.isEmpty
    if !takesTitle { context.pageTitle = target.title }
    var bundle = TemplateEngine.instantiate(content, answers: answers, in: context) { $0 == root.uuid ? page.uuid : moment.newUUID() }
    guard let made = bundle.pages.removeValue(forKey: page) else { throw .templateContentAbsent(id) }
    try SyncedContent.check(made.blocks, on: page, reads)
    try PageBlocks.writeSubpages(of: bundle, into: page, at: moment, in: &transaction)
    if variant == .page {
      try PageRecord.edit(page, in: &transaction) { record in
        if takesTitle { record.title = made.page.title }
        if record.keptIcon.stored == nil { record.keptIcon = made.page.keptIcon }
        if record.keptCover.stored == nil { record.keptCover = made.page.keptCover }
      }
    }
    return made.blocks.branches
  }
}

extension EditMoment {
  func newUUID() -> UUID { (newID() as PageID).uuid }

  /// The same moment for a page that several devices make on their own, each with the same ids. Their texts carry one version, so that the copy that loses the merge
  /// is not taken for an edit of the owner's.
  func shared() -> EditMoment { EditMoment(now: now, zone: zone, device: Self.sharedDevice) { [self] in newUUID() } }

  static let sharedDevice = "template"
}

/// Putting blocks into a page on the owner's behalf.
enum PageBlocks {
  /// A page that is there and not in the trash, itself or through what it is inside.
  static func present(_ id: PageID, _ reads: IndexReads) throws(FolioError) -> PageRecord {
    guard let page = try reads.page(id) else { throw .absent(id.ref) }
    let path = try reads.ancestors(of: id) + [page]
    guard path.allSatisfy({ $0.trashedAt == nil }) else { throw .templateWrongPlace("Page \(id) is in the trash.") }
    return page
  }

  /// A page whose blocks can be changed.
  static func editable(_ id: PageID, _ reads: IndexReads) throws(FolioError) -> PageRecord {
    let page = try present(id, reads)
    guard page.variant == .page else { throw .templateWrongPlace("\(id) is a \(page.variant.rawValue), which holds no blocks.") }
    guard !page.isLocked else { throw .templatePageLocked(id) }
    return page
  }

  static func insert(_ branches: [BlockBranch], into page: PageID, after block: BlockID?, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError)
    -> [BlockID]
  {
    let base = try IndexReads(transaction).blocks(of: page)
    var edited = base
    let ids = edited.insert(branches, at: base.position(after: block))
    try BlockWrites.commit(edited, from: base, at: moment, in: &transaction)
    return ids
  }

  /// Writes the pages of a bundle whose outermost ones are inside `page`, after the pages it has.
  static func writeSubpages(of bundle: ContentBundle, into page: PageID, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    guard !bundle.pages.isEmpty else { return }
    var bundle = bundle
    bundle.roots = bundle.pages(in: .page(page)).map(\.page.id)
    try BundleWriter.write(bundle, into: .page(page), at: moment, in: &transaction)
  }
}

extension BlockTree {
  /// Right after a block, or after the outermost table or columns it is a part of; at the end of the page when the block is gone.
  func position(after block: BlockID?) -> BlockPosition {
    guard var current = block, contains(current) else { return BlockPosition(index: roots.count) }
    while let parent = parent(of: current), !(self[parent]?.type.known?.acceptsChildren ?? false) { current = parent }
    guard let position = position(of: current) else { return BlockPosition(index: roots.count) }
    return BlockPosition(parent: position.parent, index: position.index + 1)
  }
}
