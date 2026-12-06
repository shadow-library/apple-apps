import Foundation

public struct CatalogRefreshSummary: Equatable, Sendable {
  public let indexChanged: Bool
  public let fetchedShards: [CatalogPath]
  public let skippedShards: Int
  public let droppedShards: [CatalogPath]
  public let skippedEntries: Int
}

/// Brings one source's mirror up to date: `index.json` conditionally, then only the shards whose hash changed, each saved as it arrives. The index and
/// its validator are saved last, so a refresh cut short repeats the index fetch next time and skips the shards it already saved.
public struct CatalogRefresh: Sendable {
  private let client: CatalogClient
  private let mirror: CatalogMirror

  public init(client: CatalogClient, mirror: CatalogMirror) {
    self.client = client
    self.mirror = mirror
  }

  /// A 304 for the index still repairs the mirror against the cached index, so shards a cut-short refresh left behind are fetched or dropped.
  public func run() async throws(CatalogError) -> CatalogRefreshSummary {
    let state = try await mirror.state(of: client.source)
    let index: CatalogIndex
    let validator: CatalogValidator?
    let changed: Bool
    switch try await client.fetchIndex(validator: state.index == nil ? nil : state.indexValidator) {
    case .fetched(let fetched, let fresh):
      (index, validator, changed) = (fetched, fresh, true)
    case .notModified:
      guard let cached = state.index else { throw .unexpectedStatus(304) }
      (index, validator, changed) = (cached, state.indexValidator, false)
    }
    let wanted = index.shardsToFetch(mirrored: state.shards)
    let dropped = index.shardsToDrop(mirrored: state.shards.keys)
    var skippedEntries = 0
    for shard in wanted {
      if Task.isCancelled { throw .cancelled }
      let fetched = try await client.fetchShard(shard)
      try await mirror.replaceShard(shard, with: fetched.entries, source: client.source)
      skippedEntries += fetched.skipped
    }
    if changed || !wanted.isEmpty || !dropped.isEmpty { try await mirror.saveIndex(index, validator: validator, source: client.source) }
    return CatalogRefreshSummary(
      indexChanged: changed, fetchedShards: wanted.map(\.path), skippedShards: index.shards.count - wanted.count, droppedShards: dropped,
      skippedEntries: skippedEntries)
  }

  /// The updates feed, from the mirror when the server answers 304.
  public func updates() async throws(CatalogError) -> UpdatesFeed? {
    let state = try await mirror.state(of: client.source)
    guard let path = state.index?.updates else { return nil }
    switch try await client.fetchUpdates(path, validator: state.updates == nil ? nil : state.updatesValidator) {
    case .notModified:
      return state.updates
    case .fetched(let feed, let validator):
      try await mirror.saveUpdates(feed, validator: validator, source: client.source)
      return feed
    }
  }

  /// The novel's manifest, from the mirror when the server answers 304, so a manifest whose update was cut short is still there to plan from.
  public func manifest(of novel: NovelID, at path: CatalogPath) async throws(CatalogError) -> NovelManifest {
    let cached = try await mirror.manifest(of: novel, source: client.source)
    switch try await client.fetchNovelManifest(novel, at: path, validator: cached?.validator) {
    case .notModified:
      guard let cached else { throw .unexpectedStatus(304) }
      return cached.manifest
    case .fetched(let manifest, let validator):
      try await mirror.saveManifest(manifest, validator: validator, source: client.source)
      return manifest
    }
  }
}
