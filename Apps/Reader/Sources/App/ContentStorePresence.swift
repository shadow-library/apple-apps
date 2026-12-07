import Foundation
import ReaderCore
import ShadowStore

/// The content store stays on this device (`Docs/reader-sync.md`), so a novel is on this device exactly when its book record is live there.
nonisolated struct ContentStorePresence: ContentPresence, ChapterOrdering {
  let stores: ReaderStores

  func novelsOnDevice() async throws -> Set<NovelID> {
    try await stores.content.read(Self.novels)
  }

  /// Emits after every change to the set, never for its first reading.
  func changes() -> AsyncStream<Void> {
    let reads = stores.content.observeReads(Self.novels)
    return AsyncStream { continuation in
      let task = Task {
        var isFirst = true
        do {
          for try await _ in reads {
            guard !isFirst else {
              isFirst = false
              continue
            }
            continuation.yield()
          }
        } catch {
          continuation.finish()
          return
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  func chapterIDs(for novel: NovelID) async throws -> [ChapterID]? {
    let listing = try await ContentReads(stores: stores).listing(of: novel)
    guard listing.book != nil else { return nil }
    return listing.chapters.map(\.record.chapter)
  }

  @Sendable
  static func novels(_ transaction: ReadTransaction) throws -> Set<NovelID> {
    Set(try BookRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record.novel))
  }
}
