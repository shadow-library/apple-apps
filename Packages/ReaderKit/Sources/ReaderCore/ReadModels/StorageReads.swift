import Foundation
import ShadowStore
import ShadowSync

public enum StoredNovelPlace: Sendable, Equatable {
  case library
  /// The work was removed from the library, here or on another device, and its content stayed behind.
  case removedFromLibrary
  /// No work names this content at all.
  case unknown
}

public enum ContentHolding: Sendable, Equatable {
  case complete
  case partial
  case none
}

public struct StoredNovel: Sendable, Equatable, Identifiable {
  public let novel: NovelID
  public let title: String
  public let chapterCount: Int
  public let isFinished: Bool
  public let bytes: Int
  public let holding: ContentHolding
  public let place: StoredNovelPlace
  let files: Set<BlobID>

  public var id: NovelID { novel }
  public var isOrphan: Bool { place != .library }
}

public struct StorageSummary: Sendable, Equatable {
  /// Every novel with live content, largest first.
  public let novels: [StoredNovel]
  let heldSizes: [BlobID: Int]

  /// Each held file once, though two novels may share one.
  public var totalBytes: Int { heldSizes.values.reduce(0, +) }
  public var onDevice: [StoredNovel] { novels.filter { $0.bytes > 0 } }
  public var finished: [StoredNovel] { onDevice.filter { $0.isFinished && !$0.isOrphan } }
  /// Each held file of the finished novels once, though two of them may share one.
  public var finishedBytes: Int { finished.reduce(into: Set<BlobID>()) { $0.formUnion($1.files) }.reduce(0) { $0 + (heldSizes[$1] ?? 0) } }
  public var orphans: [StoredNovel] { onDevice.filter(\.isOrphan) }
}

/// The library's works and statuses in one read of the main store, every content record in one read of the content store, and which files this device
/// holds in one more.
public struct StorageReads: Sendable {
  public let stores: ReaderStores
  private let held: @Sendable (Set<BlobID>) async throws(ContentReadError) -> Set<BlobID>

  public init(stores: ReaderStores) {
    self.init(stores: stores) { ids async throws(ContentReadError) in try await ContentBlobs.held(ids, in: stores) }
  }

  init(stores: ReaderStores, held: @escaping @Sendable (Set<BlobID>) async throws(ContentReadError) -> Set<BlobID>) {
    self.stores = stores
    self.held = held
  }

  public func summary() async throws(ContentReadError) -> StorageSummary {
    let library: StorageLibrary
    let content: StorageContent
    do {
      library = try await stores.main.read { transaction in try StorageLibrary.read(in: transaction) }
      content = try await stores.content.read { transaction in try StorageContent.read(in: transaction) }
    } catch {
      throw ContentReadError(error)
    }
    return build(library, content, held: try await held(content.blobIDs))
  }

  public func observeSummary() -> AsyncThrowingStream<StorageSummary, any Error> {
    let reads = self
    return StoreObservation.observe(
      main: stores.main.observeReads { transaction in try StorageLibrary.read(in: transaction) },
      content: stores.content.observeReads { transaction in try StorageContent.read(in: transaction) },
      derive: { content in try await reads.held(content.blobIDs) },
      build: { library, content, held in reads.build(library, content, held: held) })
  }

  private func build(_ library: StorageLibrary, _ content: StorageContent, held: Set<BlobID>) -> StorageSummary {
    let sizes = content.blobSizes
    var novels = [StoredNovel]()
    for (novel, state) in content.states {
      let blobs = state.liveBlobSizes
      guard !blobs.isEmpty || state.book.map({ !$0.isRemoved }) == true else { continue }
      let present = blobs.filter { held.contains($0.key) }
      let work = library.works[novel]
      let place: StoredNovelPlace = work.map { $0.isRemoved ? .removedFromLibrary : .library } ?? .unknown
      let holding: ContentHolding = present.count == blobs.count && !blobs.isEmpty ? .complete : present.isEmpty ? .none : .partial
      novels.append(
        StoredNovel(
          novel: novel, title: work?.record.title ?? state.book?.record.title ?? novel.text, chapterCount: state.liveChapters.count,
          isFinished: place == .library && library.finished.contains(novel), bytes: present.values.reduce(0, +), holding: holding, place: place,
          files: Set(present.keys)))
    }
    novels.sort { ($0.bytes, $1.title, $1.novel) > ($1.bytes, $0.title, $0.novel) }
    return StorageSummary(novels: novels, heldSizes: sizes.filter { held.contains($0.key) })
  }
}

struct StorageLibrary: Sendable, Equatable {
  let works: [NovelID: ReaderEntry<WorkRecord>]
  let finished: Set<NovelID>

  static func read<Source: ReaderRecordSource & ~Copyable>(in source: borrowing Source) throws -> StorageLibrary {
    let works = Dictionary(try WorkRecord.listing(in: source).entries.map { ($0.record.novel, $0) }) { first, _ in first }
    let finished = try ReadingStatusRecord.listing(in: source).entries.filter { $0.record.status.known == .finished }.map(\.record.novel)
    return StorageLibrary(works: works, finished: Set(finished))
  }
}

struct StorageContent: Sendable, Equatable {
  let states: [NovelID: ContentState]

  var blobSizes: [BlobID: Int] { states.values.reduce(into: [BlobID: Int]()) { sizes, state in sizes.merge(state.liveBlobSizes) { first, _ in first } } }
  var blobIDs: Set<BlobID> { Set(blobSizes.keys) }

  static func read<Source: ReaderRecordSource & ~Copyable>(in source: borrowing Source) throws -> StorageContent {
    let chapters = try ChapterRecord.listing(in: source).entries
    let images = try BookImageRecord.listing(in: source).entries
    let books = try BookRecord.listing(in: source).entries
    let novels = Set(chapters.map(\.record.novel) + images.map(\.record.novel) + books.map(\.record.novel))
    return StorageContent(states: try ContentState.read(novels, chapters: chapters, images: images, in: source))
  }
}
