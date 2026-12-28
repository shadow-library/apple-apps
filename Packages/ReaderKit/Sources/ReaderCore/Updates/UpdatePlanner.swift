import Foundation
import ShadowReading
import ShadowStore
import ShadowSync

enum PlannedChapter: Sendable {
  case kept(ChapterRecord, NovelManifest.Chapter)
  case fetched(NovelManifest.Chapter)
}

enum PlannedImageSource: Sendable {
  case kept(BookImageRecord, BookImageType)
  /// The cover goes into the package with its bytes even when unchanged, since the library's cover thumbnail is made from them.
  case local(BookImageRecord, NovelManifest.Image)
  case fetched(NovelManifest.Image)
}

struct PlannedImage: Sendable {
  var source: PlannedImageSource
  let listed: NovelManifest.Image
  let role: BookImageRole
  let position: Int
  let chapterNumber: Int?
}

enum PlannedWiki: Sendable {
  case kept(String)
  case fetched(NovelManifest.Wiki)

  init?(_ listed: NovelManifest.Wiki?, stored: String?) {
    guard let listed else { return nil }
    if let stored, ContentDigest.of(Data(stored.utf8)) == listed.sha256 { self = .kept(stored) } else { self = .fetched(listed) }
  }

  var bytes: Int {
    guard case .fetched(let listed) = self else { return 0 }
    return listed.bytes
  }
}

struct PackageMetadata: Sendable {
  let title: String
  let author: String?
  let language: String?
  let tags: [String]
  let contentKind: ReaderChoice<WorkKind>
  let direction: ReaderChoice<TextDirection>?
  let publicationStatus: ReaderChoice<PublicationStatus>?
  let plannedChapters: Int?
}

struct PlanningBasis: Sendable {
  let content: ContentState
  let work: WorkRecord?
  let heldCover: Bool
  let skipped: Set<ContentDigest>
  let replacesLocalRevision: Bool
}

/// One update planned against the stores as they are now. The stored chapters are listed exactly as the importer lists them, so the importer's diff
/// agrees with this one and every chapter planned as kept is one it keeps.
struct UpdateBlueprint: Sendable {
  let update: AvailableUpdate
  let chapters: [PlannedChapter]
  private(set) var images: [PlannedImage]
  let wiki: PlannedWiki?
  let metadata: PackageMetadata
  let revised: Set<ChapterID>
  let usesBundle: Bool
  let limits: ImportLimits

  var files: [CatalogFile] {
    if usesBundle, let bundle = update.bundle { return [bundle.file] }
    var files = [CatalogFile]()
    for chapter in chapters { if case .fetched(let listed) = chapter { files.append(listed.file) } }
    for image in images {
      guard case .fetched(let listed) = image.source else { continue }
      files.append(CatalogFile(path: listed.path, bytes: listed.bytes, sha256: listed.sha256, maximumBytes: min(limits.imageBytes, CatalogLimits.imageBytes)))
    }
    if case .fetched(let listed) = wiki { files.append(listed.file) }
    return files
  }

  var downloadBytes: Int { files.reduce(0) { $0 + ($1.bytes ?? 0) } }

  var spaceNeeded: Int { usesBundle ? update.spaceNeeded : downloadBytes * 2 }

  /// Checked again once a cover that could not be read back is fetched instead.
  var limitAfterCovers: UpdateLimit? {
    for image in images {
      guard case .fetched(let listed) = image.source, let size = listed.bytes, size > limits.imageBytes else { continue }
      return .imageBytes(bytes: size, limit: limits.imageBytes)
    }
    guard usesBundle || downloadBytes <= limits.totalBytes else { return .totalBytes(bytes: downloadBytes, limit: limits.totalBytes) }
    return nil
  }

  mutating func fetchCover(at index: Int) {
    guard case .local(_, let listed) = images[index].source else { return }
    images[index].source = .fetched(listed)
  }
}

struct UpdatePlanner: Sendable {
  private struct StoredKey: Hashable {
    let id: String?
    let number: Int
    let sha256: String

    init(_ chapter: StoredChapter) {
      id = chapter.id
      number = chapter.number
      sha256 = chapter.sha256
    }
  }

  let stores: ReaderStores
  let limits: ImportLimits

  func contents(of novels: Set<NovelID>) async throws(UpdateError) -> [NovelID: ContentState] {
    guard !novels.isEmpty else { return [:] }
    do {
      return try await stores.content.read { transaction in try ContentState.read(novels, in: transaction) }
    } catch {
      throw UpdateError(storing: error)
    }
  }

  func heldCover(_ content: ContentState) async throws(UpdateError) -> Bool {
    guard let cover = content.liveImages.first(where: { $0.record.role == .known(.cover) }), let blob = cover.record.blob else { return false }
    do {
      return try await stores.blobs(.content).localURL(of: blob) != nil
    } catch {
      throw .content(.blob(error))
    }
  }

  func blueprint(source: UUID, manifest: NovelManifest, entry: ShardEntry?, basis: PlanningBasis) -> UpdateBlueprint {
    let novel = manifest.id
    let content = basis.content
    let live = content.orderedLiveChapters
    let book = content.book.flatMap { $0.isRemoved ? nil : $0.record }
    var byStored = [StoredKey: ChapterRecord]()
    for stored in live {
      let key = StoredKey(StoredChapter(stored.record))
      if byStored[key] == nil { byStored[key] = stored.record }
    }
    let storedRevision = content.storedRevision
    let plan = NovelFeed.plan(
      stored: live.map { StoredChapter($0.record) }, storedRevision: storedRevision, storedImages: Set(content.liveImages.map(\.record.sha256)), manifest: manifest)
    var diffs = [String: ChapterDiff]()
    for diff in plan.diff.chapters { if let id = diff.incoming?.id, diffs[id] == nil { diffs[id] = diff } }

    var chapters = [PlannedChapter]()
    var newChapters = [UpdateChapter]()
    var revisedChapters = [UpdateChapter]()
    var revised = Set<ChapterID>()
    var unchanged = 0
    for listed in manifest.chapters {
      let diff = diffs[listed.id.text]
      let record = diff?.stored.flatMap { byStored[StoredKey($0)] }
      switch (diff?.change, record) {
      case (.same, let record?):
        chapters.append(.kept(record, listed))
        unchanged += 1
      case (.changed, let record):
        chapters.append(.fetched(listed))
        revisedChapters.append(Self.chapter(listed))
        if let record { revised.insert(record.chapter) }
      default:
        chapters.append(.fetched(listed))
        newChapters.append(Self.chapter(listed))
      }
    }
    let inSource = Set(content.listedChapters)
    let removed = plan.removed.compactMap { byStored[StoredKey($0)] }.filter { inSource.contains($0.chapter) }.map { record in
      UpdateChapter(id: record.chapter, number: record.number, title: record.title, words: record.words, bytes: record.byteCount)
    }

    let images = plannedImages(manifest, basis: basis)
    let fetchedImages = images.compactMap { image -> NovelManifest.Image? in
      guard case .fetched(let listed) = image.source else { return nil }
      return listed
    }
    let wiki = PlannedWiki(manifest.wiki, stored: book?.wiki)
    let isFirstDownload = live.isEmpty
    let unpacked = manifest.chapters.reduce(0) { $0 + $1.bytes } + manifest.images.reduce(0) { $0 + ($1.bytes ?? 0) }
    // A bundle carries no wiki.
    let bundle = isFirstDownload && wiki == nil ? plan.bundle.flatMap { $0.bytes <= limits.archiveBytes && unpacked <= limits.totalBytes ? $0 : nil } : nil
    let chapterBytes = chapters.reduce(0) { sum, planned in
      guard case .fetched(let listed) = planned else { return sum }
      return sum + listed.bytes
    }
    let bytes = bundle?.bytes ?? (chapterBytes + fetchedImages.reduce(0) { $0 + ($1.bytes ?? 0) } + (wiki?.bytes ?? 0))
    let metadata = packageMetadata(manifest, entry: entry, work: basis.work, book: book)
    let settled = basis.work.map { $0.revision == manifest.revision } ?? false
    let update = AvailableUpdate(
      novel: novel, source: source, title: metadata.title, revision: manifest.revision, storedRevision: storedRevision, newChapters: newChapters,
      revisedChapters: revisedChapters, removedChapters: removed, unchangedCount: unchanged, missingImages: fetchedImages.count, bytesToDownload: bytes,
      revisionChanged: plan.revisionChanged,
      metadataChanges: isFirstDownload ? [] : metadataChanges(metadata, manifest: manifest, work: basis.work, content: content),
      usesNumberIdentity: plan.usesNumberIdentity, isFirstDownload: isFirstDownload, bundle: bundle,
      needsSettling: !isFirstDownload && storedRevision == manifest.revision && !settled, replacesLocalRevision: basis.replacesLocalRevision,
      limitExceeded: exceeded(manifest, chapters: chapters, images: images, bytes: bytes, usesBundle: bundle != nil), manifest: manifest, entry: entry,
      spaceNeeded: bundle.map { $0.bytes + unpacked } ?? bytes * 2)
    return UpdateBlueprint(
      update: update, chapters: chapters, images: images, wiki: wiki, metadata: metadata, revised: revised, usesBundle: bundle != nil, limits: limits)
  }

  private func exceeded(_ manifest: NovelManifest, chapters: [PlannedChapter], images: [PlannedImage], bytes: Int, usesBundle: Bool) -> UpdateLimit? {
    guard manifest.chapters.count <= limits.entries else { return .chapters(count: manifest.chapters.count, limit: limits.entries) }
    guard images.count <= limits.images else { return .images(count: images.count, limit: limits.images) }
    for planned in chapters {
      guard case .fetched(let listed) = planned, listed.bytes > limits.chapterBytes else { continue }
      return .chapterBytes(listed.id, bytes: listed.bytes, limit: limits.chapterBytes)
    }
    for image in images {
      guard case .fetched(let listed) = image.source, let size = listed.bytes, size > limits.imageBytes else { continue }
      return .imageBytes(bytes: size, limit: limits.imageBytes)
    }
    guard usesBundle || bytes <= limits.totalBytes else { return .totalBytes(bytes: bytes, limit: limits.totalBytes) }
    return nil
  }

  private func plannedImages(_ manifest: NovelManifest, basis: PlanningBasis) -> [PlannedImage] {
    let existing = Dictionary(basis.content.liveImages.map { ($0.record.key, $0.record) }) { first, _ in first }
    let numbers = Dictionary(manifest.chapters.map { ($0.id, $0.number) }) { first, _ in first }
    var positions = [BookImageRole: Int]()
    var seen = Set<ReaderKey>()
    var images = [PlannedImage]()
    for listed in manifest.images {
      guard let role = BookImageRole(rawValue: listed.role.rawValue) else { continue }
      let key = ReaderKey.image(manifest.id, role: .known(role), sha256: listed.sha256)
      let stored = existing[key]
      guard seen.insert(key).inserted, stored != nil || !basis.skipped.contains(listed.sha256) else { continue }
      let position = positions[role, default: 0]
      positions[role] = position + 1
      let source: PlannedImageSource =
        if role == .cover, let stored, basis.heldCover {
          .local(stored, listed)
        } else if role != .cover, let stored, let type = BookImageType(rawValue: stored.contentType) {
          .kept(stored, type)
        } else {
          .fetched(listed)
        }
      images.append(PlannedImage(source: source, listed: listed, role: role, position: position, chapterNumber: listed.chapter.flatMap { numbers[$0] }))
    }
    return images
  }

  private func packageMetadata(_ manifest: NovelManifest, entry: ShardEntry?, work: WorkRecord?, book: BookRecord?) -> PackageMetadata {
    let tags = (entry?.tags ?? work?.tags ?? []).prefix(limits.tags).map { trimmed($0, .tag) }
    return PackageMetadata(
      title: trimmed(entry?.title ?? work?.title ?? book?.title ?? manifest.id.text, .title),
      author: (entry?.author ?? work?.author ?? book?.author).map { trimmed($0, .author) },
      language: (entry?.language ?? book?.language).map { trimmed($0, .language) }, tags: Array(tags),
      contentKind: entry.map { ReaderChoice(rawValue: $0.kind.rawValue) } ?? work?.contentKind ?? book?.contentKind ?? .known(.text), direction: book?.direction,
      publicationStatus: (entry?.status ?? manifest.status).map { ReaderChoice(rawValue: $0.rawValue) } ?? work?.publicationStatus ?? book?.publicationStatus,
      plannedChapters: entry?.plannedChapters ?? work?.plannedChapters ?? book?.plannedChapters)
  }

  func trimmed(_ text: String, _ field: ImportText) -> String {
    String(text.prefix(limits.characters(of: field)))
  }

  private func metadataChanges(_ metadata: PackageMetadata, manifest: NovelManifest, work: WorkRecord?, content: ContentState) -> Set<MetadataChange> {
    var changes = Set<MetadataChange>()
    if let work {
      if metadata.title != work.title { changes.insert(.title) }
      if metadata.author != work.author { changes.insert(.author) }
      if !metadata.tags.isEmpty, metadata.tags != work.tags { changes.insert(.tags) }
      if let status = metadata.publicationStatus, status != work.publicationStatus { changes.insert(.status) }
      if metadata.plannedChapters != work.plannedChapters { changes.insert(.plannedChapters) }
    }
    let listedCover = manifest.images.first { $0.role == .cover }?.sha256
    let storedCover = content.liveImages.first { $0.record.role == .known(.cover) }?.record.sha256
    if listedCover != storedCover { changes.insert(.cover) }
    return changes
  }

  private static func chapter(_ listed: NovelManifest.Chapter) -> UpdateChapter {
    UpdateChapter(id: listed.id, number: listed.number, title: listed.title, words: listed.words, bytes: listed.bytes)
  }
}
