import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public enum ContentReadError: ShadowError {
  case absent(EntityRef)
  case notOnDevice(EntityRef)
  case corrupt(EntityRef)
  case store(StoreError)
  case blob(BlobError)

  public var code: String {
    switch self {
    case .absent: "reader_content.absent"
    case .notOnDevice: "reader_content.not_on_device"
    case .corrupt: "reader_content.corrupt"
    case .store(let error): error.code
    case .blob(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .absent(let ref): "\(ref.kind)/\(ref.key) is not in the library."
    case .notOnDevice(let ref): "\(ref.kind)/\(ref.key) is not on this device."
    case .corrupt(let ref): "\(ref.kind)/\(ref.key) does not match its checksum."
    case .store(let error): error.errorDescription
    case .blob(let error): error.errorDescription
    }
  }
}

extension ContentReadError {
  init(_ error: StoreError) {
    if case .aborted(let underlying) = error, let failure = underlying as? ReaderRecordError, case .unreadable(let ref, _) = failure {
      self = .corrupt(ref)
      return
    }
    self = .store(error)
  }
}

public struct ContentChapter: Sendable, Equatable {
  public let record: ChapterRecord
  public let isInSource: Bool

  public var noLongerInSource: Bool { !isInSource }
}

public struct ContentListing: Sendable, Equatable {
  public let book: BookRecord?
  public let chapters: [ContentChapter]
  public let images: [BookImageRecord]
}

extension ContentListing {
  init(_ state: ContentState) {
    guard let book = state.book, !book.isRemoved else {
      self.init(book: nil, chapters: [], images: [])
      return
    }
    let listed = Set(book.record.chapters)
    let chapters = state.liveChapters.map { ContentChapter(record: $0.record, isInSource: listed.contains($0.record.chapter)) }.sorted { first, second in
      if first.record.number != second.record.number { return first.record.number < second.record.number }
      if first.isInSource != second.isInSource { return first.isInSource }
      return first.record.chapter < second.record.chapter
    }
    let images = state.liveImages.map(\.record).sorted { first, second in
      if first.role.rawValue != second.role.rawValue { return first.role.rawValue < second.role.rawValue }
      return first.position < second.position
    }
    self.init(book: book.record, chapters: chapters, images: images)
  }

  var blobSizes: [BlobID: Int] {
    var sizes = [BlobID: Int]()
    for chapter in chapters { if let blob = chapter.record.blob { sizes[blob] = chapter.record.byteCount } }
    for image in images { if let blob = image.blob { sizes[blob] = image.byteCount } }
    return sizes
  }
}

enum ContentBlobs {
  static func held(_ ids: Set<BlobID>, in stores: ReaderStores) async throws(ContentReadError) -> Set<BlobID> {
    guard !ids.isEmpty else { return [] }
    do {
      return try await stores.blobs(.content).held(among: ids)
    } catch {
      throw .blob(error)
    }
  }
}

public struct ChapterMarkdown: Sendable, Equatable {
  public let chapter: ChapterRecord
  public let text: String
}

/// The book's order is a single register, so the list follows the chapters' own numbers and uses the book only to flag chapters no longer in the source.
public struct ContentReads: Sendable {
  public let stores: ReaderStores

  public init(stores: ReaderStores) {
    self.stores = stores
  }

  public func listing(of novel: NovelID) async throws(ContentReadError) -> ContentListing {
    ContentListing(try await state(of: novel))
  }

  /// One chapter's record, read by its key without listing the store; nil when it is absent or its download was removed.
  public func chapter(_ chapter: ChapterID, of novel: NovelID) async throws(ContentReadError) -> ChapterRecord? {
    let entry: ReaderEntry<ChapterRecord>?
    do {
      entry = try await stores.content.read { transaction in try ChapterRecord.read(key: .chapter(novel, chapter), in: transaction).entry }
    } catch {
      throw ContentReadError(error)
    }
    guard let entry, !entry.isRemoved else { return nil }
    return entry.record
  }

  public func hasContent(_ novel: NovelID) async throws(ContentReadError) -> Bool {
    guard let book = try await state(of: novel).book else { return false }
    return !book.isRemoved
  }

  public func markdown(of chapter: ChapterID, in novel: NovelID) async throws(ContentReadError) -> ChapterMarkdown {
    let key = ReaderKey.chapter(novel, chapter)
    let entry = try await entry(of: ChapterRecord.self, key: key)
    guard !entry.isRemoved, let blob = entry.record.blob else { throw .notOnDevice(key.ref) }
    let data = try await verified(blob, digest: entry.record.sha256, ref: key.ref)
    guard let text = String(validating: data, as: UTF8.self) else { throw .corrupt(key.ref) }
    return ChapterMarkdown(chapter: entry.record, text: text)
  }

  public func data(of image: BookImageRecord) async throws(ContentReadError) -> Data {
    let entry = try await entry(of: BookImageRecord.self, key: image.key)
    guard !entry.isRemoved, let blob = entry.record.blob else { throw .notOnDevice(image.ref) }
    return try await verified(blob, digest: entry.record.sha256, ref: image.ref)
  }

  public func storageSize(of novel: NovelID) async throws(ContentReadError) -> Int {
    let sizes = try await state(of: novel).liveBlobSizes
    let held = try await ContentBlobs.held(Set(sizes.keys), in: stores)
    return sizes.filter { held.contains($0.key) }.values.reduce(0, +)
  }

  private func state(of novel: NovelID) async throws(ContentReadError) -> ContentState {
    do {
      return try await stores.content.read { transaction in try ContentState.read(novel, in: transaction) }
    } catch {
      throw ContentReadError(error)
    }
  }

  private func entry<Record: KeyedReaderRecord>(of _: Record.Type, key: ReaderKey) async throws(ContentReadError) -> ReaderEntry<Record> {
    let reading: ReaderReading<ReaderEntry<Record>>
    do {
      reading = try await stores.content.read { transaction in try Record.read(key: key, in: transaction) }
    } catch {
      throw .store(error)
    }
    switch reading {
    case .absent: throw .absent(key.ref)
    case .unreadable: throw .corrupt(key.ref)
    case .readable(let entry): return entry
    }
  }

  private func verified(_ blob: BlobID, digest: ContentDigest, ref: EntityRef) async throws(ContentReadError) -> Data {
    let blobs = try contentBlobs()
    let url: URL?
    do {
      url = try await blobs.localURL(of: blob)
    } catch {
      throw .blob(error)
    }
    guard let url else { throw .notOnDevice(ref) }
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch {
      throw .notOnDevice(ref)
    }
    guard ContentDigest.of(data) == digest else { throw .corrupt(ref) }
    return data
  }

  private func contentBlobs() throws(ContentReadError) -> VaultBlobs {
    do {
      return try stores.blobs(.content)
    } catch {
      throw .blob(error)
    }
  }
}
