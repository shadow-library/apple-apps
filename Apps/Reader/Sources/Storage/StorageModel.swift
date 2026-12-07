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

nonisolated struct OffloadPlan: Equatable, Identifiable {
  let entries: [StoredNovel]

  var id: [NovelID] { entries.map(\.novel) }
}

/// What the last removal did to this device's space, said only as far as it is true.
nonisolated enum StorageNotice: Equatable {
  case freed(bytes: Int)
  case freedBySync
  case freedLater

  init?(_ release: SpaceRelease) {
    if release == .postponed {
      self = .freedLater
    } else if release.downloadsAwaitSync {
      self = .freedBySync
    } else if release.freedBytes > 0 {
      self = .freed(bytes: release.freedBytes)
    } else {
      return nil
    }
  }
}

@Observable
final class StorageModel {
  let summary = ReadObserver<StorageSummary>()
  private(set) var searchIndexBytes: Int?
  private(set) var coverBytes: Int?
  private(set) var isWorking = false
  private(set) var notice: StorageNotice?
  var removing: StoredNovel?
  var offloading: OffloadPlan?
  var failure: PresentedError?
  @ObservationIgnored private let context: StorageContext

  init(context: StorageContext) {
    self.context = context
  }

  var hasCoverCache: Bool { context.covers != nil }

  /// Opening Storage also frees what earlier removals left, such as a removal made while a download was running.
  func observe() async {
    let reads = StorageReads(stores: context.content.stores)
    async let caches: Void = refreshCaches()
    async let maintenance: Void = releaseLeftovers()
    async let summary: Void = summary.run { reads.observeSummary() }
    _ = await (caches, maintenance, summary)
  }

  func refreshCaches() async {
    searchIndexBytes = try? await context.searchIndex.size()
    coverBytes = await context.covers?.cacheSize()
  }

  func offloadPlan() -> OffloadPlan? {
    guard let finished = summary.state.value?.finished, !finished.isEmpty else { return nil }
    return OffloadPlan(entries: finished)
  }

  func removeDownload(_ entry: StoredNovel) async {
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

  func dismissNotice() { notice = nil }

  private func releaseLeftovers() async {
    _ = await context.downloads.releaseLogged()
  }

  /// One release after every removal, so an offload says once what it freed.
  private func remove(_ novels: [NovelID]) async throws {
    for novel in novels {
      try await context.downloads.remove(novel)
      context.covers?.forget(novel)
    }
    notice = await context.downloads.releaseLogged().flatMap(StorageNotice.init)
  }

  private func perform(_ work: @escaping () async throws -> Void) async {
    guard !isWorking else { return }
    isWorking = true
    defer { isWorking = false }
    notice = nil
    do {
      try await work()
    } catch {
      failure = StorageErrors.presented(error)
    }
    await refreshCaches()
  }
}
