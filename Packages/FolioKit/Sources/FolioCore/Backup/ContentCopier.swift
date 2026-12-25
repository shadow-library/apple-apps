import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

/// What a copy brought in.
public struct CopiedContent: Sendable, Equatable {
  /// The new outermost pages, in order: the one new folder for a backup, the pages themselves for a file of pages.
  public let roots: [PageID]
  public let templates: [TemplateID]
  /// How many pages, folders, databases and rows were made, templates' own pages not counted.
  public let pages: Int
  /// Attachments the pages name whose files could not be put back.
  public let missing: [MissingAttachment]
  /// What a copy never takes along.
  public let leftOut: LeftOut

  public struct LeftOut: Sendable, Equatable {
    public var versions = 0
    public var conflicts = 0
    /// Pages that were in the trash or inside one that was.
    public var trashed = 0

    public init() {}
  }
}

/// What is copied out of a scratch workspace, in parts small enough that typing and syncing go on between them, with the new id of everything.
private struct CopyPlan: Sendable {
  let roots: [PageID]
  let templates: [TemplateRecord]
  let parts: [[PageID]]
  let pages: Int
  let trashed: Int
  let tags: [TagRecord]
  let ids: BundleIDs

  init(partRecords: Int, makeID: () -> UUID, in reads: IndexReads) throws(FolioError) {
    templates = try reads.templates().sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }
    let forest = PageForest(try reads.all(PageRecord.self), templates: Set(templates.map(\.id)))
    roots = forest.roots
    trashed = forest.trashed
    pages = forest.live.count
    tags = try reads.tags()
    let copied = forest.live + forest.templated

    let weights = try reads.weights()
    var parts = [[PageID]]()
    var weight = partRecords
    for page in copied {
      let own = 1 + (weights[page.id.text] ?? 0)
      if weight + own > partRecords, weight > 0 {
        parts.append([])
        weight = 0
      }
      parts[parts.count - 1].append(page.id)
      weight += own
    }
    self.parts = parts.isEmpty ? [[]] : parts
    ids = try reads.newIDs(for: copied, templates: templates, makeID)
  }
}

extension IndexReads {
  /// How many blocks and cells each page has.
  fileprivate func weights() throws(FolioError) -> [String: Int] {
    try run { database in
      let sql = [FolioKind.block, .cell].map { "SELECT owner FROM \(IndexTable.name(of: $0))" }.joined(separator: " UNION ALL ")
      let rows = try Row.fetchCursor(database, sql: "SELECT owner, count(*) AS total FROM (\(sql)) GROUP BY owner")
      var weights = [String: Int]()
      while let row = try rows.next() { weights[row["owner"]] = row["total"] }
      return weights
    }
  }

  /// Every folder as a page that leads to what was in it, as an import from other apps makes one where no folder can be.
  fileprivate func foldersAsPages(_ moment: EditMoment) throws(FolioError) -> [PageID: PageContent] {
    let pages = try PageForest(in: self).live
    let folders = Set(pages.filter { $0.variant == .folder }.map(\.id))
    var bundle = ContentBundle()
    for page in pages {
      let isInFolder = page.place.container.parent.map(folders.contains) ?? false
      guard folders.contains(page.id) || isInFolder else { continue }
      if !isInFolder { bundle.roots.append(page.id) }
      bundle.pages[page.id] = PageContent(page, database: page.variant == .database ? DatabaseContent(views: try views(of: page.id)) : nil)
    }
    return bundle.settlingFolders(allowed: false, moment).pages.filter { folders.contains($0.key) }
  }

  /// One table of ids for the whole copy, so that a reference is followed into any part. What is not copied has no entry, and a reference to it keeps its id.
  fileprivate func newIDs(for pages: [PageRecord], templates: [TemplateRecord], _ makeID: () -> UUID) throws(FolioError) -> BundleIDs {
    var old = pages.map(\.id.uuid) + templates.map(\.id.uuid)
    let copied = Set(pages.map(\.id.text))
    let owned = try run { database in
      var owners = copied
      var owned = [UUID]()
      for kind in [FolioKind.block, .property, .view, .option] {
        let rows = try Row.fetchCursor(database, sql: "SELECT key, owner FROM \(IndexTable.name(of: kind))")
        while let row = try rows.next() {
          let key: String = row["key"]
          guard owners.contains(row["owner"]), let id = UUID(uuidString: key) else { continue }
          owned.append(id)
          if kind == .property { owners.insert(key) }
        }
      }
      return owned
    }
    old += owned
    // Siblings that share a rank are ordered by id, so the new ids keep the order of the old ones.
    let new = old.map { _ in makeID() }.sorted()
    var ids = BundleIDs(of: ContentBundle(), makeID)
    // `BundleIDs` keeps one table for ids of every kind.
    for (old, new) in zip(old.sorted(), new) { ids.assign(PageID(new), to: PageID(old)) }
    return ids
  }
}

/// Writes a copy of an archive's pages into a workspace. A copy of more than one part is hidden in the trash until its last write, so that a stop leaves nothing half
/// made in sight.
struct ContentCopier {
  private let archive: ArchiveReader
  private let scratch: FolioWorkspace
  private let target: FolioWorkspace
  private let files: [BlobID: ArchiveManifest.File]
  private var finder: AttachmentFinder
  var partRecords = 2_000

  private var blobs: [BlobID: BlobID] = [:]
  private var settled = Set<BlobID>()
  private var missing = [MissingAttachment]()

  init(_ archive: ArchiveReader, through scratch: FolioWorkspace, into target: FolioWorkspace, source: AttachmentSource?) {
    self.archive = archive
    self.scratch = scratch
    self.target = target
    files = Dictionary(uniqueKeysWithValues: archive.manifest.files.map { ($0.blob, $0) })
    finder = AttachmentFinder(source)
  }

  /// Puts the pages at the end of the container, or into one new folder there.
  mutating func copy(into container: PageContainer, folder title: String?, _ progress: BackupProgressHandler) async throws -> CopiedContent {
    let moment = target.moment()
    let limit = partRecords
    let plan = try await scratch.read { reads in try CopyPlan(partRecords: limit, makeID: { (moment.newID() as PageID).uuid }, in: reads) }
    let (end, known, lastTemplate, takesFolders) = try await target.read { reads in
      try reads.checkTakesPages(container)
      let takesFolders = try container.parent.map { try reads.page($0)?.variant.known == .folder } ?? true
      return (try reads.pages(in: container).last?.place.rank, try reads.tags(), try reads.templates().map(\.rank).max(), takesFolders)
    }
    let settled = takesFolders || title != nil ? [:] : try await scratch.read { reads in try reads.foldersAsPages(moment) }
    let folder = title.map { title in
      PageRecord(id: moment.newID(), variant: .folder, createdAt: moment.millis, title: title, place: PagePlace(container, rank: Rank.between(end, nil) ?? .first))
    }
    let tags = TagMatch(plan.tags, with: known) { moment.newID() }
    var usedTags = Set<TagID>()
    let roots = plan.roots.map { plan.ids($0) }
    let heads = folder.map { [$0.id] } ?? roots
    let ranks = Rank.between(folder == nil ? end : nil, nil, count: plan.roots.count) ?? []
    guard ranks.count == plan.roots.count else { throw FolioError(.invalidRecord, "The container has no room for more pages.") }
    let places = Dictionary(uniqueKeysWithValues: zip(roots, ranks).map { ($0, PagePlace(folder.map { .page($0.id) } ?? container, rank: $1)) })
    let templates = plan.templates.asCopies(after: lastTemplate, copied: Set(plan.parts.joined()))

    var written = [EntityRef]()
    do {
      for (index, part) in plan.parts.enumerated() {
        try Task.checkCancellation()
        let isLast = index == plan.parts.count - 1
        var bundle = try await scratch.read { reads in try reads.bundle(of: part, scope: .only) }
        if isLast { bundle.templates = templates }
        for id in part {
          guard let page = settled[id] else { continue }
          bundle.pages[id]?.page = page.page
          bundle.pages[id]?.blocks = page.blocks
        }
        try await settle(bundle.mentions)
        bundle = bundle.replacing(blobs).renamed(plan.ids).asCopy(at: places, tags: tags)
        if index == 0, let folder { bundle.pages[folder.id] = PageContent(folder) }
        usedTags.formUnion(bundle.namedTags)
        bundle.tags = isLast ? tags.added.filter { usedTags.contains($0.key) } : [:]
        if !isLast { for head in heads { bundle.pages[head]?.page.trashedAt = moment.millis } }
        let copy = bundle
        written += try await target.write { moment, transaction in
          try BundleWriter.write(copy, at: moment, in: &transaction)
          if isLast { for head in heads where copy.pages[head] == nil { try PageRecord.edit(head, in: &transaction) { $0.trashedAt = nil } } }
          return transaction.changes.map { EntityRef(kind: $0.entity, key: $0.key) }
        }
        progress(BackupProgress(.records, index + 1, of: plan.parts.count))
      }
    } catch {
      await Self.takeBack(written, from: target)
      throw error
    }
    var leftOut = CopiedContent.LeftOut()
    leftOut.versions = archive.manifest.counts.versions
    leftOut.conflicts = archive.manifest.counts.conflicts
    leftOut.trashed = plan.trashed
    return CopiedContent(roots: heads, templates: templates.map { plan.ids($0.id) }, pages: plan.pages, missing: missing.sorted { $0.id < $1.id }, leftOut: leftOut)
  }

  /// Sees that the workspace has the file of every attachment about to be named. One it already holds, byte for byte, is shared, as a duplicated page shares its files;
  /// any other gets a new id.
  private mutating func settle(_ mentions: AttachmentMentions) async throws {
    var named = mentions.declared
    for blob in mentions.possible where named[blob] == nil && files[blob] != nil { named[blob] = "" }
    for (blob, name) in named.sorted(by: { $0.key < $1.key }) where settled.insert(blob).inserted {
      try Task.checkCancellation()
      let file = files[blob].flatMap { $0.state == .included ? $0 : nil }
      if let held = try await target.localURL(of: blob) {
        guard let digest = file?.digest, sha256Hex(try Data(contentsOf: held, options: .alwaysMapped)) != digest else { continue }
      }
      guard let store = target.blobs else {
        missing.append(MissingAttachment(id: blob, name: name))
        continue
      }
      if let file {
        blobs[blob] = try await store.put(try archive.content(of: file))
      } else if let url = try await finder.url(of: blob) {
        // The source may have fetched the workspace's own file, which then needs no second copy.
        if try await store.localURL(of: blob) == nil { blobs[blob] = try await store.put(contentsOf: url) }
      } else {
        missing.append(MissingAttachment(id: blob, name: name))
      }
    }
  }

  /// Runs to its end even when the copy was cancelled. What cannot be taken back stays in the trash.
  private static func takeBack(_ written: [EntityRef], from workspace: FolioWorkspace) async {
    let refs = Array(Set(written))
    let work = Task {
      for start in stride(from: 0, to: refs.count, by: 2_000) {
        try await workspace.write { _, transaction in for ref in refs[start..<min(start + 2_000, refs.count)] { try PageRecord.purge(ref, in: &transaction) } }
      }
    }
    _ = await work.result
  }
}

/// An archive's tags as the workspace knows them: one of the same name is the same tag, whatever its case.
private struct TagMatch: Sendable {
  private var ids: [TagID: TagID] = [:]
  /// Tags the workspace lacks, under their new ids.
  private(set) var added: [TagID: TagRecord] = [:]

  init(_ tags: [TagRecord], with known: [TagRecord], _ makeID: () -> TagID) {
    var names = Dictionary(known.map { (Self.folded($0.name), $0.id) }) { min($0, $1) }
    for tag in tags.sorted(by: { $0.id < $1.id }) {
      let name = Self.folded(tag.name)
      let id = names[name] ?? makeID()
      if names[name] == nil {
        added[id] = tag
        added[id]?.id = id
      }
      names[name] = id
      ids[tag.id] = id
    }
  }

  /// A tag that is gone from the archive too is dropped, and two that became one are named once.
  func callAsFunction(_ tags: [TagID]) -> [TagID] {
    var seen = Set<TagID>()
    return tags.compactMap { ids[$0] }.filter { seen.insert($0).inserted }
  }

  /// Follows tags in what a newer build wrote.
  func callAsFunction(_ json: JSONValue) -> JSONValue { json.mappingStrings { text in TagID(text).flatMap { ids[$0]?.text } ?? text } }

  private static func folded(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased() }
}

extension ContentBundle {
  /// The pages as new ones: out of the favorites, the outermost where they are told to go, with the workspace's own tags. The places name the workspace's pages, so
  /// this comes after the pages have their new ids.
  fileprivate func asCopy(at places: [PageID: PagePlace], tags: TagMatch) -> ContentBundle {
    var bundle = self
    bundle.pages = pages.mapValues { content in
      var content = content
      if let place = places[content.page.id] { content.page.place = place }
      content.page.favorite = nil
      content.tags = tags(content.tags)
      if let views = content.database?.views { content.database?.views = views.map { $0.mappingTags(tags) } }
      return content
    }
    return bundle
  }

  fileprivate var namedTags: Set<TagID> {
    pages.values.reduce(into: []) { named, content in
      named.formUnion(content.tags)
      for view in content.database?.views ?? [] { named.formUnion(view.filter?.tags ?? []) }
    }
  }
}

extension ViewRecord {
  fileprivate func mappingTags(_ tags: TagMatch) -> ViewRecord {
    guard let filter else { return self }
    var view = self
    view.filter = filter.mappingTags(tags)
    return view
  }
}

extension FilterNode {
  fileprivate func mappingTags(_ match: TagMatch) -> FilterNode {
    switch self {
    case .all(let nodes): return .all(nodes.map { $0.mappingTags(match) })
    case .any(let nodes): return .any(nodes.map { $0.mappingTags(match) })
    case .unknown(let json): return .unknown(match(json))
    case .condition(var condition):
      guard case .tags(let tags) = condition.operand else { return self }
      condition.operand = .tags(match(tags))
      return .condition(condition)
    }
  }

  fileprivate var tags: [TagID] {
    switch self {
    case .all(let nodes), .any(let nodes): nodes.flatMap(\.tags)
    case .condition(let condition): if case .tags(let tags) = condition.operand { tags } else { [] }
    case .unknown(let json): json.strings.compactMap { TagID($0) }
    }
  }
}

extension [TemplateRecord] {
  /// Templates whose page came along, after those the workspace has. A recurring one is paused, or it would start making pages the owner did not ask for.
  fileprivate func asCopies(after last: Rank?, copied: Set<PageID>) -> [TemplateRecord] {
    let kept = filter { copied.contains($0.root) }
    let ranks = Rank.between(last, nil, count: kept.count) ?? kept.map(\.rank)
    return zip(kept, ranks).map { template, rank in
      var copy = template
      copy.rank = rank
      copy.recurrence?.isPaused = true
      if let database = template.database, !copied.contains(database) { copy.database = nil }
      if let destination = template.destination, !copied.contains(destination) { copy.destination = nil }
      return copy
    }
  }
}

extension IndexReads {
  /// A container that is gone or in the trash takes nothing.
  fileprivate func checkTakesPages(_ container: PageContainer) throws(FolioError) {
    switch container {
    case .workspace: return
    case .page(let id), .database(let id): guard try isLive(id) else { throw .absent(id.ref) }
    case .template(let id): guard try template(id) != nil else { throw .absent(id.ref) }
    }
  }
}
