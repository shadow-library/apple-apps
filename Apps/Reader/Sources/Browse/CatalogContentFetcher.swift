import Foundation
import ReaderCore
import ShadowCore
import ShadowStore

nonisolated struct CatalogContentFetcher: ContentFetcher {
  let service: CatalogService
  let updates: any UpdateService
  var sideEffects: any UpdateSideEffects = NoUpdateSideEffects()

  func offers(for novel: NovelID) async -> [ContentOffer] {
    guard let source = try? await linkedSource(of: novel), let summary = try? await service.sources().first(where: { $0.id == source }) else { return [] }
    return [ContentOffer(id: summary.id.uuidString.lowercased(), name: summary.name, detail: summary.host)]
  }

  func fetch(_ offer: ContentOffer, for novel: NovelID) async throws {
    guard let source = UUID(uuidString: offer.id) else { throw BrowseError.unknownOffer }
    _ = try await download(novel, from: source) { _ in }
  }

  func genres(of novel: NovelID) async -> [NovelGenre] {
    guard let source = try? await linkedSource(of: novel) else { return [] }
    return (try? await service.entry(novel, source: source))?.genres ?? []
  }

  /// True when this call put the novel in the library. `follow` is the one write that creates a catalog novel's record, so a novel that wasn't followed
  /// (read here, never from a screen's possibly stale copy) is unfollowed again.
  @discardableResult
  func add(_ entry: ShardEntry, from source: UUID) async throws -> Bool {
    let before = try await standing(of: entry.id)
    try await updates.follow(entry, from: source)
    if !before.followed { try await service.writes.follow(entry.id, false) }
    return !before.inLibrary
  }

  func download(_ novel: NovelID, from source: UUID, progress: @escaping @Sendable (UpdateProgress) -> Void) async throws -> UpdateOutcome {
    // A listing older than the catalog still names the old manifest, which stays published, so the old revision would be downloaded.
    if let summary = try await service.sources().first(where: { $0.id == source }) { _ = try? await service.refresh(summary) }
    let plan = try await updates.update(for: novel, from: source)
    if let limit = plan.limitExceeded { throw UpdateError.exceedsLimit(limit) }
    let outcome = try await updates.apply(plan, progress: progress)
    await sideEffects.indexedRegardless(outcome)
    return outcome
  }

  private func standing(of novel: NovelID) async throws -> (inLibrary: Bool, followed: Bool) {
    try await service.stores.main.read { transaction in
      guard let entry = try WorkRecord.read(key: .work(novel), in: transaction).entry, !entry.isRemoved else { return (false, false) }
      return (true, entry.record.followed)
    }
  }

  private func linkedSource(of novel: NovelID) async throws -> UUID? {
    try await service.stores.main.read { transaction in try WorkRecord.read(key: .work(novel), in: transaction).entry?.record.source?.source }
  }
}

nonisolated enum BrowseError: ShadowError, Equatable {
  case unknownOffer

  var code: String {
    switch self {
    case .unknownOffer: "reader_browse.unknown_offer"
    }
  }

  var errorDescription: String? {
    switch self {
    case .unknownOffer: "The download names no catalog in the library."
    }
  }
}
