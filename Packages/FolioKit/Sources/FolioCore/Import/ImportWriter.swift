import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync
import Synchronization

/// What an import brought in.
public struct ImportOutcome: Sendable, Equatable {
  /// The new outermost pages, in order: the one folder everything went into, or the pages themselves.
  public let roots: [PageID]
  public let counts: ImportPlan.Counts
  /// Attachments the pages name whose files could not be read.
  public let missing: [MissingAttachment]
  /// The tags the workspace lacked.
  public let tags: [TagID]
}

extension Importer {
  /// Writes what a plan holds to the end of a container and gives the new pages. `folder` is the title of a new folder it all goes under; nil puts the pages into the
  /// container themselves. Inside a page or a database, where no folder can be, folders become pages. Everything stays in the trash until the last write has brought it
  /// out, so a stop leaves nothing half made in sight, and what a failed import wrote is taken back.
  @concurrent
  @discardableResult
  public func apply(_ plan: ImportPlan, into container: PageContainer = .workspace, folder: String? = nil, progress: @escaping ImportProgressHandler = { _ in })
    async throws(FolioError) -> ImportOutcome
  {
    try await ImportWork.run {
      guard !plan.isEmpty else { return ImportOutcome(roots: [], counts: plan.counts, missing: [], tags: []) }
      let moment = workspace.moment()
      // New ids each time, since those of an import that was stopped or deleted are spent.
      let content = plan.bundle.renamed { (moment.newID() as PageID).uuid }
      let bundle = try await workspace.read { reads in try content.placed(in: PagePlacement(container, in: reads), folder: folder, moment) }
      let (files, missing) = try await putFiles(of: plan, progress)
      let tags = try await workspace.store.read { transaction in try TagPairs(bundle.tags, in: transaction) { moment.newID() } }
      try await write(bundle, into: container, files: files, tags: tags, progress)
      return ImportOutcome(roots: bundle.roots, counts: plan.counts, missing: missing, tags: tags.added.map(\.id))
    }
  }

  /// Deletes what an import that never came to its end left behind, on disk and in the trash. Call it once at launch; it leaves an import that is still running alone, and a
  /// page the owner has taken out of the trash. Gives how many pages that was.
  @concurrent
  @discardableResult
  public func cleanUp() async throws(FolioError) -> Int {
    ImportScratch.removeLeftovers(before: workspace.moment().now)
    let left = try await workspace.read { reads in try UnfinishedImports.pages(in: reads) }.filter { !UnfinishedImports.isRunning($0) }
    guard !left.isEmpty else { return 0 }
    let hidden = try await workspace.read { reads in try left.filter { id in try reads.page(id)?.trashedAt != nil } }
    let deleted = try await PageWrites(workspace).deleteForever(hidden)
    try await workspace.write { _, transaction in try UnfinishedImports.forget(left, in: transaction.database) }
    return deleted.pages
  }

  // Attachments.

  /// Puts the files into the workspace before any page names them. One that is damaged is left out and told; one that is gone since the plan was made stops the import.
  private func putFiles(of plan: ImportPlan, _ progress: ImportProgressHandler) async throws -> (files: [BlobID: FileReference], missing: [MissingAttachment]) {
    let names = plan.bundle.fileNames
    var files = [BlobID: FileReference]()
    var missing = [MissingAttachment]()
    for (blob, use) in names where plan.attachments[blob] == nil {
      if try await workspace.localURL(of: blob) == nil { missing.append(MissingAttachment(id: blob, name: use.name)) }
    }
    let items = plan.attachments.values.sorted { ($0.file.path, $0.reference.blob) < ($1.file.path, $1.reference.blob) }
    let total = plan.counts.attachmentBytes
    var done = 0
    if !items.isEmpty { progress(ImportProgress(.attachments, 0, of: total)) }
    var reader = ImportFileReader(plan.archives)
    for item in items {
      try Task.checkCancellation()
      if let file = try await put(item, &reader) {
        files[item.reference.blob] = file
      } else {
        missing.append(MissingAttachment(id: item.reference.blob, name: item.reference.name))
      }
      done += item.file.bytes
      progress(ImportProgress(.attachments, done, of: total))
    }
    return (files, missing.sorted { ($0.name, $0.id) < ($1.name, $1.id) })
  }

  private func put(_ item: AttachmentShelf.Item, _ reader: inout ImportFileReader) async throws -> FileReference? {
    guard let blobs = workspace.blobs else { return nil }
    let content: Data
    do {
      content = try reader.content(of: item.file)
    } catch is ZipArchiveError {
      return nil
    } catch {
      throw FolioError(.importOutdated, "\(item.file.path) cannot be read any more.", cause: error)
    }
    var file = item.reference
    file.bytes = content.count
    // A name can be wrong about what is in the file, and a picture that cannot be shown is worse than another word for it.
    if let type = FileType.identifier(ofContent: content), file.type == FileType.data || (FileType.isImage(type) && FileType.isImage(file.type)) { file.type = type }
    if file.width == nil, let size = PictureSize.read(content) { (file.width, file.height) = size }
    do throws(BlobError) {
      file.blob = try await blobs.put(content)
    } catch {
      throw FolioError.wrapping(error)
    }
    return file
  }

  // Pages.

  private func write(_ bundle: ContentBundle, into container: PageContainer, files: [BlobID: FileReference], tags: TagPairs, _ progress: ImportProgressHandler) async throws {
    let parts = bundle.parts(of: partRecords)
    let heads = bundle.roots
    let isHidden = parts.count > 1
    if isHidden { UnfinishedImports.begin(heads) }
    defer { if isHidden { UnfinishedImports.end(heads) } }
    var done = 0
    var places = [PageID: PagePlace]()
    progress(ImportProgress(.pages, 0, of: bundle.pages.count))
    do {
      for (index, part) in parts.enumerated() {
        try Task.checkCancellation()
        let isLast = index == parts.count - 1
        var pages = [PageID: PageContent]()
        for id in part {
          pages[id] = bundle.pages[id]?.mappingFiles { file in
            guard let new = files[file.blob] else { return file }
            // The page may have a name of its own for the file.
            return FileReference(blob: new.blob, name: file.name, type: new.type, bytes: new.bytes, width: new.width, height: new.height)
          }.mappingTags(tags)
        }
        let (content, known) = (ContentBundle(pages: pages), places)
        places = try await workspace.write { moment, transaction in
          var content = content
          let places = index == 0 ? try Self.places(for: heads, in: container, &transaction) : known
          for (head, place) in places { content.pages[head]?.page.place = place }
          if !isLast { for head in heads { content.pages[head]?.page.trashedAt = moment.millis } }
          try content.checkParents(in: IndexReads(transaction))
          try content.write(at: moment, &transaction)
          if index == 0, isHidden { try UnfinishedImports.note(heads, in: transaction.database) }
          guard isLast else { return places }
          for tag in tags.added { try tag.put(in: &transaction) }
          for head in heads where content.pages[head] == nil { try PageRecord.edit(head, in: &transaction) { $0.trashedAt = nil } }
          if isHidden { try UnfinishedImports.forget(heads, in: transaction.database) }
          return places
        }
        done += part.count
        progress(ImportProgress(.pages, done, of: bundle.pages.count))
      }
    } catch {
      if isHidden { await takeBack(heads) }
      throw error
    }
  }

  /// The end of the container as it is now.
  private static func places(for heads: [PageID], in container: PageContainer, _ transaction: inout WriteTransaction) throws(FolioError) -> [PageID: PagePlace] {
    let reads = IndexReads(transaction)
    let placement = try PagePlacement(container, in: reads)
    let plan = try placement.plan(heads.count, at: .last, in: reads)
    try PageRecord.shift(plan, in: &transaction)
    return Dictionary(uniqueKeysWithValues: zip(heads, plan.inserted).map { ($0, PagePlace(placement.container, rank: $1)) })
  }

  /// Runs to its end even when the import was cancelled. What cannot be taken back stays in the trash until `cleanUp`.
  private func takeBack(_ heads: [PageID]) async {
    let workspace = workspace
    let work = Task {
      try await PageWrites(workspace).deleteForever(heads)
      try await workspace.write { _, transaction in try UnfinishedImports.forget(heads, in: transaction.database) }
    }
    _ = await work.result
  }
}

extension UpkeepStep.Name {
  public static let imports: Self = "imports"
}

extension UpkeepStep {
  /// Deletes what a stopped import left behind; `Importer.cleanUp` as a step of the workspace's upkeep.
  public static let imports = UpkeepStep(.imports, .eachTime) { workspace in try await Importer(workspace).cleanUp() }
}

/// The outermost pages of imports that are still being written. Only this device knows them, since only it can go on or give up.
private enum UnfinishedImports {
  static let name = "fo_local_import"
  private static let running = Mutex<Set<PageID>>([])

  static func begin(_ pages: [PageID]) { running.withLock { $0.formUnion(pages) } }

  static func end(_ pages: [PageID]) { running.withLock { $0.subtract(pages) } }

  static func isRunning(_ page: PageID) -> Bool { running.withLock { $0.contains(page) } }

  static func note(_ pages: [PageID], in database: Database) throws {
    try database.execute(sql: "CREATE TABLE IF NOT EXISTS \(name) (page TEXT PRIMARY KEY) STRICT, WITHOUT ROWID")
    try database.execute(sql: "INSERT OR IGNORE INTO \(name) (page) SELECT value FROM json_each(?)", arguments: [KeyList.text(pages)])
  }

  static func forget(_ pages: [PageID], in database: Database) throws {
    guard try database.tableExists(name) else { return }
    try database.execute(sql: "DELETE FROM \(name) WHERE page IN (SELECT value FROM json_each(?))", arguments: [KeyList.text(pages)])
  }

  static func pages(in reads: IndexReads) throws(FolioError) -> [PageID] {
    try reads.run { database in
      guard try database.tableExists(name) else { return [] }
      return try String.fetchAll(database, sql: "SELECT page FROM \(name) ORDER BY page").compactMap { PageID($0) }
    }
  }
}

/// The import's tags as the workspace knows them: one of the same name is the same tag, whatever its case.
private struct TagPairs: Sendable {
  private var ids: [TagID: TagID] = [:]
  /// Tags the workspace lacks.
  private(set) var added = [TagRecord]()

  init(_ tags: [TagID: TagRecord], in transaction: ReadTransaction, _ makeID: () -> TagID) throws(FolioError) {
    guard !tags.isEmpty else { return }
    let known = Dictionary(try IndexReads(transaction).tags().map { (TagName.folded($0.name), $0.id) }) { min($0, $1) }
    for tag in tags.values.sorted(by: { $0.id < $1.id }) {
      if let id = known[TagName.folded(tag.name)] {
        ids[tag.id] = id
        continue
      }
      var id = tag.id
      switch try TagRecord.read(id, in: transaction) {
      case .absent: break
      case .readable(let entry) where entry.isRemoved: break
      // The id belongs to a tag that was renamed since, or is spent.
      case .readable, .purged, .unreadable: id = makeID()
      }
      ids[tag.id] = id
      added.append(TagRecord(id: id, name: tag.name, color: tag.color))
    }
  }

  subscript(tag: TagID) -> TagID? { ids[tag] }
}

extension PageContent {
  fileprivate func mappingTags(_ pairs: TagPairs) -> PageContent {
    var content = self
    content.tags = tags.compactMap { pairs[$0] }
    if let views = database?.views { content.database?.views = views.map { $0.mappingTags { pairs[$0] } } }
    return content
  }
}

extension ContentBundle {
  /// The pages as they go into a container: under one new folder, if one is wanted, and without folders where none can be.
  fileprivate func placed(in placement: PagePlacement, folder title: String?, _ moment: EditMoment) throws(FolioError) -> ContentBundle {
    let holdsFolders = placement.parent.map { $0.variant == .folder } ?? true
    var bundle = self
    if let title {
      let folder = PageRecord(
        id: moment.newID(), variant: .folder, createdAt: moment.millis, title: PageTitle.oneLine(title).trimmingCharacters(in: .whitespaces),
        place: PagePlace(placement.container, rank: .first))
      bundle.pages[folder.id] = PageContent(folder)
      for root in roots { if let rank = bundle.pages[root]?.page.place.rank { bundle.pages[root]?.page.place = PagePlace(.page(folder.id), rank: rank) } }
      bundle.roots = [folder.id]
    }
    bundle = bundle.settlingFolders(allowed: holdsFolders, moment)
    for root in bundle.roots { if let page = bundle.pages[root]?.page { try placement.check(page.variant, of: root) } }
    return bundle
  }

  /// Pages after the ones they are in, so many together that a part has about `size` records.
  fileprivate func parts(of size: Int) -> [[PageID]] {
    var parts = [[PageID]]()
    var weight = size
    for id in PageTree(self).ordered {
      guard let content = pages[id] else { continue }
      let database = content.database.map { $0.properties.count + $0.options.count + $0.views.count } ?? 0
      let own = 1 + content.blocks.placed.count + content.cells.count + content.tags.count + database
      if weight + own > size, weight > 0 {
        parts.append([])
        weight = 0
      }
      parts[parts.count - 1].append(id)
      weight += own
    }
    return parts
  }

  /// A page's tags keep their order, which is the one they were added in.
  fileprivate mutating func write(at moment: EditMoment, _ transaction: inout WriteTransaction) throws(FolioError) {
    var tags = [(page: PageID, tags: [TagID])]()
    for (id, content) in pages where !content.tags.isEmpty {
      tags.append((id, content.tags))
      pages[id]?.tags = []
    }
    try BundleWriter.write(self, at: moment, in: &transaction)
    for (page, own) in tags.sorted(by: { $0.page < $1.page }) {
      for (step, tag) in own.enumerated() { try PageTagRecord(page: page, tag: tag, addedAt: moment.millis + Int64(step)).put(in: &transaction) }
    }
  }
}
