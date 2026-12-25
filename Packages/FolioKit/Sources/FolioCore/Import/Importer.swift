import Foundation
import ShadowSync

/// Brings pages from other apps into the workspace: exports from Notion, folders of Markdown, web pages, tables, texts and pictures. `plan` reads and says what it found;
/// `apply` writes it. Nothing in the files is run, followed out of them, or fetched.
public struct Importer: Sendable {
  let workspace: FolioWorkspace
  /// How many records one write holds, so that typing and syncing go on in between.
  var partRecords = 2_000

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Reads everything the files, folders and archives hold and writes nothing. What cannot come along is in the plan's warnings. Files outside the app's own folders have to
  /// stay open to it until the plan is applied.
  @concurrent
  public func plan(_ urls: [URL], options: ImportOptions = ImportOptions(), progress: @escaping ImportProgressHandler = { _ in }) async throws(FolioError) -> ImportPlan {
    try await ImportWork.run {
      if urls.contains(where: { ImportSource.format(of: $0) != nil }) { throw FolioError(.importNative, "This is a file of the app itself.") }
      let moment = workspace.moment()
      let scratch = ImportScratch(moment)
      var collector = FileCollector(options.limits, scratch)
      let sets = try collector.collect(urls)
      var reader = ImportFileReader(collector.archives, opened: collector.opened)
      var imports = try sets.enumerated().map { number, set in try SetImport(set, number: number, options: options, moment: moment, scratch: scratch, reader: &reader) }

      let named = imports.reduce(into: RecordedPages.Outside()) { named, item in if let recorded = item.recorded { named.formUnion(recorded.outside) } }
      let live = try await workspace.read { reads in try RecordedPages.Outside.live(named, in: reads) }

      let total = imports.reduce(0) { $0 + $1.steps }
      var done = 0
      progress(ImportProgress(.reading, 0, of: total))
      var notes = collector.notes
      var bundle = ContentBundle()
      var attachments = [BlobID: AttachmentShelf.Item]()
      var roots = [(name: String, pages: [PageID])]()
      for index in imports.indices {
        try imports[index].run(&reader, imports[index].recorded?.outside.intersection(live) ?? RecordedPages.Outside()) {
          done += 1
          progress(ImportProgress(.reading, done, of: total))
        }
        let content = try imports[index].bundle()
        bundle.pages.merge(content.pages) { first, _ in first }
        bundle.tags.merge(content.tags) { first, _ in first }
        attachments.merge(imports[index].shelf.items) { first, _ in first }
        roots.append((imports[index].name, content.roots))
        notes.add(imports[index].notes)
      }
      guard bundle.pages.count <= options.limits.pages else { throw FolioError.importTooLarge(bundle.pages.count, options.limits.pages, "pages") }
      bundle.gather(roots, moment)
      bundle = bundle.settlingFolders(allowed: true, moment)
      try await noteMissingFiles(of: bundle, attachments, &notes)
      let origin: ImportPlan.Origin = imports.contains { $0.record != nil } ? .folio : imports.contains(where: \.isNotion) ? .notion : .files
      return ImportPlan(
        bundle, origin, attachments: attachments, archives: collector.archives, scratch: scratch, warnings: notes.warnings, title: imports.count == 1 ? imports[0].name : nil)
    }
  }

  /// The app's own record can name an attachment that is neither among the files nor in the workspace.
  private func noteMissingFiles(of bundle: ContentBundle, _ attachments: [BlobID: AttachmentShelf.Item], _ notes: inout ImportNotes) async throws {
    for (blob, use) in bundle.fileNames.sorted(by: { $0.key < $1.key }) where attachments[blob] == nil {
      if try await workspace.localURL(of: blob) == nil { notes.add(.attachmentMissing, bundle.pages[use.page]?.page.title ?? "", use.name) }
    }
  }
}

extension ContentBundle {
  /// Every attachment a page names, with its name and one page that does.
  var fileNames: [BlobID: (name: String, page: PageID)] {
    var names = [BlobID: (name: String, page: PageID)]()
    for (page, content) in pages.sorted(by: { $0.key < $1.key }) {
      for (blob, name) in content.fileNames where names[blob]?.name.isEmpty ?? true { names[blob] = (name, page) }
    }
    return names
  }

  /// Puts what several folders or archives hold into one folder each, so that they do not mix.
  fileprivate mutating func gather(_ sets: [(name: String, pages: [PageID])], _ moment: EditMoment) {
    let filled = sets.filter { !$0.pages.isEmpty }
    roots = filled.count == 1 ? filled[0].pages : []
    guard filled.count > 1 else { return }
    for set in filled {
      guard !set.name.isEmpty else {
        roots += set.pages
        continue
      }
      // One folder that came in is not put into another of its own name.
      if set.pages.count == 1, let only = pages[set.pages[0]]?.page, only.variant == .folder {
        roots.append(only.id)
        continue
      }
      let folder = PageRecord(id: moment.newID(), variant: .folder, createdAt: moment.millis, title: PageTitle.oneLine(set.name), place: PagePlace(.workspace, rank: .first))
      pages[folder.id] = PageContent(folder)
      for page in set.pages { if let rank = pages[page]?.page.place.rank { pages[page]?.page.place = PagePlace(.page(folder.id), rank: rank) } }
      roots.append(folder.id)
    }
    for (root, rank) in zip(roots, Rank.between(nil, nil, count: roots.count) ?? []) { pages[root]?.page.place = PagePlace(.workspace, rank: rank) }
  }
}

extension PageContent {
  /// Every attachment the page shows, holds as a value, or has as its icon, its cover or the icon of a view.
  var fileNames: [(blob: BlobID, name: String)] {
    var names = [(blob: BlobID, name: String)]()
    for icon in [page.icon] + (database?.views ?? []).map(\.options.icon) { if case .image(let blob) = icon { names.append((blob, "")) } }
    if case .image(let file, _) = page.cover { names.append((file.blob, file.name)) }
    for entry in blocks.placed.values where !entry.block.attributes.isEmpty {
      if let file = entry.block.attributes.file { names.append((file.blob, file.name)) }
      if case .image(let blob) = entry.block.attributes.icon { names.append((blob, "")) }
    }
    for value in cells.values { if case .files(let files) = value { names += files.map { ($0.blob, $0.name) } } }
    return names
  }

  /// The page with other files in place of those it names.
  func mappingFiles(_ file: (FileReference) -> FileReference) -> PageContent {
    func icon(_ icon: PageIcon?) -> PageIcon? {
      guard case .image(let blob) = icon else { return icon }
      return .image(file(FileReference(blob: blob, name: "", type: FileType.data, bytes: 0)).blob)
    }
    var content = self
    content.page.icon = icon(page.icon)
    if case .image(let picture, let offset) = page.cover { content.page.cover = .image(file(picture), offset: offset) }
    for (id, entry) in blocks.placed where !entry.block.attributes.isEmpty {
      let attributes = entry.block.attributes
      guard attributes.file != nil || attributes.icon != nil else { continue }
      content.blocks.update(id) { block in
        if let own = attributes.file { block.attributes.file = file(own) }
        if attributes.icon != nil { block.attributes.icon = icon(attributes.icon) }
      }
    }
    for (index, view) in (database?.views ?? []).enumerated() where view.options.icon != nil { content.database?.views[index].options.icon = icon(view.options.icon) }
    content.cells = cells.mapValues { value in if case .files(let files) = value { .files(files.map(file)) } else { value } }
    return content
  }
}
