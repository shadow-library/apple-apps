import Foundation
import Observation
import ReaderCore
import ShadowAppShell

struct StorageContext {
  let reads: LibraryReads
  let content: ContentReads
  let downloads: any DownloadRemoving
  let searchIndex: any SearchIndexMaintenance
  let covers: CoverRepository?
}

/// What a size depends on; progress and ratings change the library list without changing it, so they never trigger a new measurement.
nonisolated struct StorageShape: Equatable {
  struct Novel: Equatable {
    let novel: NovelID
    let title: String
    let chapterCount: Int
    let isFinished: Bool
    let revision: String?
    let isOnDevice: Bool
  }

  let novels: [Novel]

  init(list: LibraryList) {
    novels = list.items.map { item in
      Novel(
        novel: item.work.novel, title: item.work.title, chapterCount: item.work.chapterCount, isFinished: item.status?.known == .finished,
        revision: item.work.revision, isOnDevice: item.isOnDevice)
    }
  }
}

nonisolated struct StorageEntry: Equatable, Identifiable {
  let novel: NovelID
  let title: String
  let chapterCount: Int
  let isFinished: Bool
  let bytes: Int

  var id: NovelID { novel }
}

nonisolated struct StorageSummary: Equatable {
  let entries: [StorageEntry]

  init(entries: [StorageEntry]) {
    self.entries = entries.sorted { ($0.bytes, $1.title, $1.novel) > ($1.bytes, $0.title, $0.novel) }
  }

  var novelBytes: Int { entries.reduce(0) { $0 + $1.bytes } }
  var finished: [StorageEntry] { entries.filter(\.isFinished) }
  var finishedBytes: Int { finished.reduce(0) { $0 + $1.bytes } }
}

nonisolated struct OffloadPlan: Equatable, Identifiable {
  let entries: [StorageEntry]

  var id: [NovelID] { entries.map(\.novel) }
  var bytes: Int { entries.reduce(0) { $0 + $1.bytes } }
}

@Observable
final class StorageModel {
  private(set) var summary = Loadable<StorageSummary>.loading
  private(set) var searchIndexBytes: Int?
  private(set) var coverBytes: Int?
  private(set) var isWorking = false
  var removing: StorageEntry?
  var offloading: OffloadPlan?
  var failure: PresentedError?
  @ObservationIgnored private let context: StorageContext
  @ObservationIgnored private var shape: StorageShape?

  init(context: StorageContext) {
    self.context = context
  }

  var hasCoverCache: Bool { context.covers != nil }

  func observe() async {
    async let caches: Void = refreshCaches()
    do {
      for try await list in context.reads.observeList(LibraryQuery(sort: .title)) {
        let next = StorageShape(list: list)
        guard next != shape || summary.value == nil else { continue }
        shape = next
        await measure(next)
      }
    } catch is CancellationError {
    } catch {
      summary = .failed(LibraryErrors.presented(error))
    }
    await caches
  }

  func refreshCaches() async {
    searchIndexBytes = try? await context.searchIndex.size()
    coverBytes = await context.covers?.cacheSize()
  }

  func offloadPlan() -> OffloadPlan? {
    guard let finished = summary.value?.finished, !finished.isEmpty else { return nil }
    return OffloadPlan(entries: finished)
  }

  func removeDownload(_ entry: StorageEntry) async {
    await perform { try await self.remove([entry.novel]) }
  }

  func offload(_ plan: OffloadPlan) async {
    await perform { try await self.remove(plan.entries.map(\.novel)) }
  }

  func clearSearchIndex() async {
    await perform { try await self.context.searchIndex.clear() }
  }

  func clearCovers() async {
    await perform { await self.context.covers?.clearCache() }
  }

  func dismissFailure() { failure = nil }

  private func remove(_ novels: [NovelID]) async throws {
    for novel in novels {
      try await context.downloads.remove(novel)
      context.covers?.forget(novel)
    }
  }

  private func perform(_ work: @escaping () async throws -> Void) async {
    guard !isWorking else { return }
    isWorking = true
    defer { isWorking = false }
    do {
      try await work()
    } catch {
      failure = StorageErrors.presented(error)
    }
    if let shape { await measure(shape) }
    await refreshCaches()
  }

  private func measure(_ shape: StorageShape) async {
    do {
      var entries = [StorageEntry]()
      for novel in shape.novels {
        let bytes = try await context.content.storageSize(of: novel.novel)
        guard bytes > 0 else { continue }
        entries.append(StorageEntry(novel: novel.novel, title: novel.title, chapterCount: novel.chapterCount, isFinished: novel.isFinished, bytes: bytes))
      }
      summary = .loaded(StorageSummary(entries: entries))
    } catch {
      summary = .failed(StorageErrors.presented(error))
    }
  }
}
