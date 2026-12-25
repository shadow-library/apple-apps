import Foundation

/// Saves some pages, a database or templates to one file, with everything inside them and their attachments, to be brought into this or any other workspace. The file
/// names neither the workspace nor the versions of its pages.
public struct BundleArchive: Sendable {
  public static let fileExtension = "foliopages"
  /// The uniform type identifier of the files, which is also their format's name.
  public static let typeIdentifier = ArchiveFormat.pages.rawValue

  private let workspace: FolioWorkspace
  private let appVersion: String

  public init(_ workspace: FolioWorkspace, appVersion: String) {
    self.workspace = workspace
    self.appVersion = appVersion
  }

  /// A file name to offer, made from the title of what is saved.
  public static func fileName(for title: String) -> String { ArchiveName.file(title, extension: fileExtension) }

  /// Saves pages in the order given, and templates. A page inside another one that is saved too stays inside it, and a database's row saved without its database
  /// loses its values, which are the database's. A synced block becomes a copy of what it shows, unless its reusable block is saved too.
  @concurrent
  public func save(
    _ pages: [PageID], templates: [TemplateID] = [], to url: URL, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> BackupResult {
    let (bundle, shown) = try await workspace.read { reads in
      var bundle = ContentBundle()
      func add(_ id: PageID) throws {
        let found = try reads.bundle(of: [id])
        bundle.pages.merge(found.pages) { first, _ in first }
        bundle.tags.merge(found.tags) { first, _ in first }
      }
      // From the outside in, so that a page is only outermost when no other one brings it along.
      var roots = Set<PageID>()
      for page in try Set(pages).map({ (id: $0, depth: try reads.ancestors(of: $0).count) }).sorted(by: { ($0.depth, $0.id) < ($1.depth, $1.id) })
      where bundle.pages[page.id] == nil {
        try add(page.id)
        roots.insert(page.id)
      }
      bundle.roots = pages.filter { roots.remove($0) != nil }
      for id in Set(templates).sorted() {
        guard let template = try reads.template(id) else { throw FolioError.absent(id.ref) }
        try add(template.root)
        bundle.templates.append(template)
      }
      bundle = try reads.addingRowTemplates(to: bundle)
      let shown = try reads.addShownBlocks(to: &bundle)
      return (try reads.keepingLinks(in: bundle), shown)
    }
    return try await save(bundle, unlinking: shown, to: url, source: source, progress)
  }

  /// Saves a bundle, whose attachments are the workspace's.
  @concurrent
  public func save(
    _ bundle: ContentBundle, to url: URL, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> BackupResult {
    try await save(bundle, unlinking: [], to: url, source: source, progress)
  }

  private func save(
    _ bundle: ContentBundle, unlinking shown: [TemplateID], to url: URL, source: AttachmentSource?, _ progress: @escaping BackupProgressHandler
  ) async throws(FolioError) -> BackupResult {
    var bundle = bundle
    for root in bundle.roots { bundle.pages[root]?.page.trashedAt = nil }
    let content = bundle
    return try await BackupWork.run {
      let scratch = try ArchiveScratch(for: workspace)
      defer { scratch.close() }
      try await scratch.workspace.write { moment, transaction in try BundleWriter.write(content, into: .workspace, at: moment, in: &transaction) }
      for template in shown { try await TemplateWrites(scratch.workspace).deleteForever(template) }
      return try await ArchiveJob(
        format: .pages, store: scratch.workspace.store, blobs: workspace.blobs, moment: workspace.moment(), appVersion: appVersion
      ).write(to: url, source: source, progress)
    }
  }

  /// Reads the whole file through and says what is in it, without writing anything.
  @concurrent
  public static func inspect(_ url: URL, progress: @escaping BackupProgressHandler = { _ in }) async throws(FolioError) -> BackupSummary {
    try await BackupWork.run {
      let reader = try ArchiveReader(url, as: .pages)
      try reader.verify(progress)
      return BackupSummary(reader.manifest)
    }
  }

  /// The pages as they are in the file, for a look before they are brought in. Their ids and attachments are the file's: write them only with `bringIn`.
  @concurrent
  public func contents(of url: URL) async throws(FolioError) -> ContentBundle {
    try await ArchiveScratch.using(url, as: .pages, for: workspace) { _, scratch in
      try await scratch.read { reads in
        let templates = try reads.templates()
        let pages = try reads.all(PageRecord.self)
        var bundle = try reads.bundle(of: pages.map(\.id), scope: .only)
        bundle.roots = PageForest(pages, templates: Set(templates.map(\.id))).roots
        bundle.templates = templates
        return bundle
      }
    }
  }

  /// Puts the pages at the end of a container and the templates after those there are, always under new ids, so that a file can be brought in twice.
  @concurrent
  public func bringIn(
    from url: URL, into container: PageContainer = .workspace, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> CopiedContent {
    try await ArchiveScratch.using(url, as: .pages, for: workspace, progress: progress) { reader, scratch in
      var copier = ContentCopier(reader, through: scratch, into: workspace, source: source)
      return try await copier.copy(into: container, folder: nil, progress)
    }
  }
}

extension IndexReads {
  /// Adds the reusable blocks that synced blocks in the bundle show, a deleted one that is still shown included, and gives those that were not in it.
  fileprivate func addShownBlocks(to bundle: inout ContentBundle) throws(FolioError) -> [TemplateID] {
    var known = Set(bundle.templates.map(\.id))
    var queue = bundle.syncedTemplates
    var added = [TemplateID]()
    while let id = queue.popFirst() {
      guard known.insert(id).inserted, let template = try DeletedTemplates.recordOrLive(id, self), try page(template.root) != nil else { continue }
      let content = try TemplateContent.load(template, in: self).bundle
      queue.formUnion(content.syncedTemplates)
      bundle.pages.merge(content.pages) { first, _ in first }
      bundle.tags.merge(content.tags) { first, _ in first }
      bundle.templates += content.templates + [template]
      added.append(id)
    }
    return added
  }
}

extension ContentBundle {
  fileprivate var syncedTemplates: Set<TemplateID> { Set(pages.values.flatMap { $0.blocks.placed.values.compactMap(\.block.syncedTemplate) }) }
}
