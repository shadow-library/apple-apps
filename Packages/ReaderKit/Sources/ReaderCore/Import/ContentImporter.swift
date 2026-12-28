import Foundation
import ShadowReading
import ShadowStore
import ShadowSync

public struct ImportOutcome: Sendable, Equatable {
  public let novel: NovelID
  public let revision: String
  public let isUpdate: Bool
  public let stored: [ChapterID]
  public let noLongerInSource: [ChapterID]
  public let blobsPut: Int
}

enum ImportStage: Sendable, Equatable {
  case blobsStored
  case contentSwapped
}

/// Two stores, written in order: blobs, then one content-store write that swaps the book to the new revision, then the library's work in the main store. A
/// stop after the blobs leaves the previous revision as it was and blobs nothing names, which the sync kernel's collector or `ContentRelease` frees; a stop
/// after the swap leaves the new content readable with the work behind it, and running the import again settles the work and changes nothing else.
public struct ContentImporter: Sendable {
  public static let coverThumbBytes = 512 * 1024

  public let stores: ReaderStores
  private let limits: ImportLimits
  private let checkpoint: @Sendable (ImportStage) async throws(ContentWriteError) -> Void
  private let clock: LibraryClock?

  public init(stores: ReaderStores) {
    self.init(stores: stores) { _ async throws(ContentWriteError) in }
  }

  /// Stamps a novel's first import at `clock` rather than the main store's wall clock, as a seed that must read the same on every run does.
  public init(stores: ReaderStores, clock: @escaping LibraryClock) {
    self.init(stores: stores, clock: clock) { _ async throws(ContentWriteError) in }
  }

  init(
    stores: ReaderStores, limits: ImportLimits = .standard, clock: LibraryClock? = nil,
    checkpoint: @escaping @Sendable (ImportStage) async throws(ContentWriteError) -> Void
  ) {
    self.stores = stores
    self.limits = limits
    self.clock = clock
    self.checkpoint = checkpoint
  }

  public func preview(_ package: ReadingPackage) async throws(ContentWriteError) -> ImportPreview {
    try package.validate(within: limits)
    let novel = package.novel
    let (content, index): (ContentState, BlobIndex)
    let work: ReaderEntry<WorkRecord>?
    do {
      (content, index) = try await stores.content.read { transaction in try BlobIndex.read(novel, in: transaction) }
      work = try await stores.main.read { transaction in try Self.work(novel, in: transaction) }
    } catch {
      throw .failure(error)
    }
    let digests = Set(package.chapters.map(\.sha256) + package.images.map(\.sha256))
    let candidates = content.blobs.union(digests.flatMap { index.byDigest[$0] ?? [] })
    let blobs = try contentBlobs()
    var held = Set<BlobID>()
    for blob in candidates.sorted() where try await isHeld(blob, in: blobs) { held.insert(blob) }
    var thumbDigest: ContentDigest?
    if package.cover != nil, let thumb = work?.record.coverThumb { thumbDigest = try await BlobWriter.digest(of: thumb, in: try mainBlobs()) }
    return try ImportPreview(package: package, content: content, index: index, work: work, held: held, coverThumbDigest: thumbDigest)
  }

  /// One import of a novel into a store runs at a time in this process; another one meanwhile is refused with `importInProgress`.
  public func apply(_ package: ReadingPackage, preview: ImportPreview) async throws(ContentWriteError) -> ImportOutcome {
    let gate = ImportGate.Key(store: ImportGate.Library(stores), novel: package.novel)
    guard await ImportGate.shared.enter(gate) else { throw .importInProgress(package.novel) }
    let result: Result<ImportOutcome, ContentWriteError>
    do {
      result = .success(try await applying(package, preview: preview))
    } catch {
      result = .failure(error)
    }
    await ImportGate.shared.leave(gate)
    return try result.get()
  }

  private func applying(_ package: ReadingPackage, preview: ImportPreview) async throws(ContentWriteError) -> ImportOutcome {
    guard preview.package == package else { throw .previewMismatch }
    var content = BlobWriter(blobs: try contentBlobs())
    var chapterBlobs = [ChapterID: BlobID]()
    for plan in preview.chapters {
      if case .untouched(let blob) = plan.blob {
        chapterBlobs[plan.chapter] = blob
        continue
      }
      let chapter = package.chapters[plan.index]
      chapterBlobs[plan.chapter] = try await content.store(chapter.payload, digest: chapter.sha256, from: plan.blob)
    }
    var imageBlobs = [BlobID?]()
    for plan in preview.images {
      if case .untouched(let blob) = plan.blob {
        imageBlobs.append(blob)
        continue
      }
      let image = package.images[plan.index]
      imageBlobs.append(try await content.store(image.payload, digest: image.sha256, from: plan.blob))
    }
    let thumb = try await coverThumb(package, plan: preview.coverThumb)
    try await checkpoint(.blobsStored)
    try await swapContent(package, preview: preview, chapterBlobs: chapterBlobs, imageBlobs: imageBlobs, reused: content.reused)
    try await checkpoint(.contentSwapped)
    try await settleWork(package, coverThumb: thumb.blob)
    let stored = preview.chapters.filter { $0.change == .new || $0.change == .changed }.map(\.chapter)
    return ImportOutcome(
      novel: package.novel, revision: package.revision, isUpdate: preview.isUpdate, stored: stored, noLongerInSource: preview.noLongerInSource,
      blobsPut: content.puts + thumb.puts)
  }

  private func swapContent(
    _ package: ReadingPackage, preview: ImportPreview, chapterBlobs: [ChapterID: BlobID], imageBlobs: [BlobID?], reused: Set<BlobID>
  ) async throws(ContentWriteError) {
    let novel = package.novel
    let numbered = Dictionary(preview.chapters.map { (package.chapters[$0.index].number, $0.chapter) }) { first, _ in first }
    do {
      _ = try await stores.content.write { transaction in
        let (state, index) = try BlobIndex.read(novel, in: transaction)
        guard state == preview.basis, reused.allSatisfy({ index.named[$0] != nil }) else { throw ContentWriteError.previewOutdated }
        for plan in preview.chapters {
          let chapter = package.chapters[plan.index]
          let unchanged = plan.existing.map { !$0.isRemoved && $0.record.sha256 == chapter.sha256 } ?? false
          let record = ChapterRecord(
            novel: novel, chapter: plan.chapter, number: chapter.number, title: chapter.title, sha256: chapter.sha256, words: chapter.words,
            blob: chapterBlobs[plan.chapter], byteCount: chapter.byteCount, revision: unchanged ? plan.existing?.record.revision : package.revision)
          try record.save(in: &transaction)
          if plan.existing?.isRemoved == true { try ChapterRecord.restore(record.ref, in: &transaction) }
        }
        for (plan, blob) in zip(preview.images, imageBlobs) {
          let image = package.images[plan.index]
          let record = BookImageRecord(
            novel: novel, role: .known(image.role), sha256: image.sha256, chapter: image.chapterNumber.flatMap { numbered[$0] }, blob: blob,
            contentType: image.type.rawValue, byteCount: image.byteCount, caption: image.caption, position: image.position,
            files: [image.file] + image.aliases)
          try record.save(in: &transaction)
          if plan.existing?.isRemoved == true { try BookImageRecord.restore(record.ref, in: &transaction) }
        }
        for retired in preview.retiredImages {
          try BookImageRecord.edit(retired.ref, in: &transaction) { $0.blob = nil }
          try BookImageRecord.remove(retired.ref, in: &transaction)
        }
        let book = BookRecord(
          novel: novel, title: package.title, author: package.author, language: package.language, contentKind: package.contentKind, direction: package.direction,
          publicationStatus: package.publicationStatus, revision: package.revision, plannedChapters: package.plannedChapters, chapters: preview.chapters.map(\.chapter),
          gallery: package.gallery, wiki: package.wiki)
        try book.save(in: &transaction)
        if preview.basis.book?.isRemoved == true { try BookRecord.restore(book.ref, in: &transaction) }
      }
    } catch {
      throw .failure(error)
    }
  }

  private func settleWork(_ package: ReadingPackage, coverThumb: BlobID?) async throws(ContentWriteError) {
    let novel = package.novel
    let addedAt = Int64(((clock?() ?? stores.main.wallClock()).timeIntervalSince1970 * 1_000).rounded(.down))
    let book: ReaderEntry<BookRecord>?
    do {
      book = try await stores.content.read { transaction in try BookRecord.read(key: .book(novel), in: transaction).entry }
    } catch {
      throw .failure(error)
    }
    guard let book, !book.isRemoved, book.record.revision == package.revision else { throw .previewOutdated }
    do {
      _ = try await stores.main.write { transaction in
        let current = try Self.work(novel, in: transaction)
        var work = current?.record ?? WorkRecord(novel: novel, title: package.title, chapterCount: 0)
        work.title = package.title
        work.author = package.author ?? work.author
        work.contentKind = package.contentKind
        work.publicationStatus = package.publicationStatus ?? work.publicationStatus
        work.revision = package.revision
        work.chapterCount = package.chapters.count
        work.plannedChapters = package.plannedChapters ?? work.plannedChapters
        if !package.tags.isEmpty { work.tags = package.tags }
        work.coverThumb = coverThumb
        try work.save(in: &transaction)
        if current?.isRemoved == true { try WorkRecord.restore(work.ref, in: &transaction) }
        let status = ReaderKey.status(novel)
        switch try ReadingStatusRecord.read(key: status, in: transaction) {
        case .absent: try ReadingStatusRecord(novel: novel, status: .known(.reading), addedAtMillis: max(0, addedAt)).create(in: &transaction)
        case .readable: break
        case .unreadable(let reason): throw ReaderRecordError.unreadable(status.ref, reason)
        }
      }
    } catch {
      throw .failure(error)
    }
  }

  private func coverThumb(_ package: ReadingPackage, plan: CoverThumbPlan) async throws(ContentWriteError) -> (blob: BlobID?, puts: Int) {
    let source: BlobSource
    switch plan {
    case .clear: return (nil, 0)
    case .kept(let blob): source = .kept(blob)
    case .put: source = .put
    }
    guard let cover = package.cover else { return (nil, 0) }
    var writer = BlobWriter(blobs: try mainBlobs())
    let blob = try await writer.store(cover.payload, digest: cover.sha256, from: source)
    return (blob, writer.puts)
  }

  private func isHeld(_ blob: BlobID, in blobs: VaultBlobs) async throws(ContentWriteError) -> Bool {
    do {
      return try await blobs.localURL(of: blob) != nil
    } catch {
      throw .blob(error)
    }
  }

  private func contentBlobs() throws(ContentWriteError) -> VaultBlobs {
    do {
      return try stores.blobs(.content)
    } catch {
      throw .blob(error)
    }
  }

  private func mainBlobs() throws(ContentWriteError) -> VaultBlobs {
    do {
      return try stores.blobs(.main)
    } catch {
      throw .blob(error)
    }
  }

  private static func work<Source: ReaderRecordSource & ~Copyable>(_ novel: NovelID, in source: borrowing Source) throws -> ReaderEntry<WorkRecord>? {
    let key = ReaderKey.work(novel)
    switch try WorkRecord.read(key: key, in: source) {
    case .absent: return nil
    case .readable(let entry): return entry
    case .unreadable(let reason): throw ReaderRecordError.unreadable(key.ref, reason)
    }
  }
}

private struct BlobWriter {
  let blobs: VaultBlobs
  private(set) var puts = 0
  private(set) var reused = Set<BlobID>()
  private var stored = [ContentDigest: BlobID]()

  init(blobs: VaultBlobs) {
    self.blobs = blobs
  }

  mutating func store(_ payload: BlobPayload, digest: ContentDigest, from source: BlobSource) async throws(ContentWriteError) -> BlobID {
    if let blob = stored[digest] { return blob }
    switch source {
    case .kept(let blob):
      if try await Self.digest(of: blob, in: blobs) == digest {
        stored[digest] = blob
        return blob
      }
    case .reused(let blob):
      if try await Self.digest(of: blob, in: blobs) == digest {
        stored[digest] = blob
        reused.insert(blob)
        return blob
      }
    case .put, .untouched:
      break
    }
    do {
      let blob: BlobID
      switch payload {
      case .data(let data):
        guard ContentDigest.of(data) == digest else { throw ContentWriteError.invalidPackage("content does not match its checksum") }
        blob = try await blobs.put(data)
      case .file(let url):
        guard ContentDigest.of(fileAt: url) == digest else { throw ContentWriteError.invalidPackage("content does not match its checksum") }
        blob = try await blobs.put(contentsOf: url)
      }
      puts += 1
      stored[digest] = blob
      return blob
    } catch let error as ContentWriteError {
      throw error
    } catch let error as BlobError {
      throw .blob(error)
    } catch {
      throw .invalidPackage("content could not be stored")
    }
  }

  static func digest(of blob: BlobID, in blobs: VaultBlobs) async throws(ContentWriteError) -> ContentDigest? {
    let url: URL?
    do {
      url = try await blobs.localURL(of: blob)
    } catch {
      throw .blob(error)
    }
    guard let url, let data = try? Data(contentsOf: url) else { return nil }
    return ContentDigest.of(data)
  }
}

/// Imports of different novels run side by side; maintenance of a store's blobs runs alone, so it never sees a blob an import has put and not yet named.
actor ImportGate {
  /// Every `ReaderStores` opened on one library's files is the same library here, however many a process opens.
  enum Library: Hashable, Sendable {
    case files(String)
    case memory(ObjectIdentifier)

    init(_ stores: ReaderStores) {
      guard let directory = stores.content.blobDirectory else {
        self = .memory(ObjectIdentifier(stores.content))
        return
      }
      let parent = directory.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
      self = .files(parent.appending(path: directory.lastPathComponent).path(percentEncoded: false))
    }
  }

  struct Key: Hashable {
    let store: Library
    let novel: NovelID
  }

  static let shared = ImportGate()

  private var running = Set<Key>()
  private var maintaining = Set<Library>()
  private var waiting = [CheckedContinuation<Void, Never>]()

  func enter(_ key: Key) async -> Bool {
    while maintaining.contains(key.store) { await withCheckedContinuation { waiting.append($0) } }
    return running.insert(key).inserted
  }

  func leave(_ key: Key) {
    running.remove(key)
  }

  func enterMaintenance(of store: Library) -> Bool {
    guard !running.contains(where: { $0.store == store }) else { return false }
    return maintaining.insert(store).inserted
  }

  func leaveMaintenance(of store: Library) {
    maintaining.remove(store)
    let resumed = waiting
    waiting.removeAll()
    for waiter in resumed { waiter.resume() }
  }
}
