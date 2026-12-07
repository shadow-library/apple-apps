import Foundation
import ShadowStore
import ShadowSync

public struct NovelChapters: Sendable, Equatable {
  public let novel: NovelID
  public let listing: ContentListing
  public let marks: [ChapterMark]
  public let progress: MergedProgress?
  public let bytesOnDevice: Int

  public var isOnDevice: Bool { listing.book != nil }
  public var words: Int { marks.reduce(0) { $0 + $1.words } }
}

/// A novel's stored chapters with their marks, the progress merged in the book's order, and the bytes of its text and images this device holds.
public struct ChapterReads: Sendable {
  public let stores: ReaderStores
  private let policy: ProgressPolicy
  private let held: @Sendable (Set<BlobID>) async throws(ContentReadError) -> Set<BlobID>

  public init(stores: ReaderStores, policy: ProgressPolicy = .standard) {
    self.init(stores: stores, policy: policy) { ids async throws(ContentReadError) in try await ContentBlobs.held(ids, in: stores) }
  }

  init(stores: ReaderStores, policy: ProgressPolicy, held: @escaping @Sendable (Set<BlobID>) async throws(ContentReadError) -> Set<BlobID>) {
    self.stores = stores
    self.policy = policy
    self.held = held
  }

  public func chapters(of novel: NovelID) async throws(ContentReadError) -> NovelChapters {
    let rows: [ReadingProgressRecord]
    let state: ContentState
    do {
      rows = try await stores.main.read { transaction in try Self.progressRows(of: novel, in: transaction) }
      state = try await stores.content.read { transaction in try ContentState.read(novel, in: transaction) }
    } catch {
      throw ContentReadError(error)
    }
    let listing = ContentListing(state)
    return build(novel, rows: rows, listing: listing, held: try await held(Set(listing.blobSizes.keys)))
  }

  public func observeChapters(of novel: NovelID) -> AsyncThrowingStream<NovelChapters, any Error> {
    let reads = self
    return StoreObservation.observe(
      main: stores.main.observeReads { transaction in try Self.progressRows(of: novel, in: transaction) },
      content: stores.content.observeReads { transaction in ContentListing(try ContentState.read(novel, in: transaction)) },
      derive: { listing in try await reads.held(Set(listing.blobSizes.keys)) },
      build: { rows, listing, held in reads.build(novel, rows: rows, listing: listing, held: held) })
  }

  private func build(_ novel: NovelID, rows: [ReadingProgressRecord], listing: ContentListing, held: Set<BlobID>) -> NovelChapters {
    let progress = MergedProgress.merge(rows: rows, chapterOrder: listing.book?.chapters, policy: policy)
    let sizes = listing.blobSizes
    return NovelChapters(
      novel: novel, listing: listing, marks: ChapterMarks.marks(for: listing, progress: progress, policy: policy), progress: progress,
      bytesOnDevice: sizes.filter { held.contains($0.key) }.values.reduce(0, +))
  }

  private static func progressRows<Source: ReaderRecordSource & ~Copyable>(of novel: NovelID, in source: borrowing Source) throws -> [ReadingProgressRecord] {
    try ReadingProgressRecord.listing(in: source).entries.filter { !$0.isRemoved && $0.record.novel == novel }.map(\.record).sorted {
      ($0.updatedAtMillis, $0.device.uuidString) < ($1.updatedAtMillis, $1.device.uuidString)
    }
  }
}
