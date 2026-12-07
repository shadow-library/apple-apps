import Foundation
import OSLog
import ReaderCore
import ShadowCore

nonisolated protocol SearchIndexMaintenance: Sendable {
  func size() async throws -> Int
  func clear() async throws
  func removeNovel(_ novel: NovelID) async throws
}

nonisolated struct ChapterTextIndexMaintenance: SearchIndexMaintenance {
  let index: ChapterTextIndex

  func size() async throws -> Int { try await index.searchIndexSize() }

  func clear() async throws { try await index.clear() }

  func removeNovel(_ novel: NovelID) async throws { try await index.removeNovel(novel) }
}

nonisolated struct NoSearchIndex: SearchIndexMaintenance {
  func size() async throws -> Int { 0 }

  func clear() async throws {}

  func removeNovel(_ novel: NovelID) async throws {}
}

nonisolated protocol DownloadRemoving: Sendable {
  func remove(_ novel: NovelID) async throws
  func releaseUnused() async throws -> SpaceRelease
}

extension DownloadRemoving {
  /// A release that fails frees its files at the next one, so the failure is logged by its code and nothing is shown.
  func releaseLogged() async -> SpaceRelease? {
    do {
      return try await releaseUnused()
    } catch {
      DownloadRemover.log.error("space release failed: \((error as? any ShadowError)?.code ?? "unknown", privacy: .public)")
      return nil
    }
  }
}

/// An index row left behind is pruned by the next rebuild, so an index failure is logged rather than undoing the removal. Removal frees no space by
/// itself: `releaseUnused` does, on a library that never joined sync, once per batch of removals.
nonisolated struct DownloadRemover: DownloadRemoving {
  static let log = Logger(subsystem: "com.shadow.apps.reader", category: "storage")

  let stores: ReaderStores
  let searchIndex: any SearchIndexMaintenance

  func remove(_ novel: NovelID) async throws {
    _ = try await ContentRemoval.removeDownload(of: novel, in: stores)
    do {
      try await searchIndex.removeNovel(novel)
    } catch {
      Self.log.error("search index removal failed: \(Self.code(of: error), privacy: .public)")
    }
  }

  func releaseUnused() async throws -> SpaceRelease {
    try await ContentRelease.releaseUnused(in: stores)
  }

  private static func code(of error: any Error) -> String {
    (error as? SearchIndexError)?.code ?? "unknown"
  }
}
