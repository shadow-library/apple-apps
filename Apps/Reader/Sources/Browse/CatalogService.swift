import Foundation
import OSLog
import ReaderCore
import ShadowStore

nonisolated struct CatalogSourceSummary: Equatable, Identifiable, Sendable {
  let id: UUID
  let name: String
  let url: SourceURL
  let indexedAt: Date?

  init(_ record: SourceRecord) {
    id = record.id
    name = record.name
    url = record.url
    indexedAt = record.indexedAtMillis.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
  }

  var host: String { CatalogAddress.host(of: url) }
}

nonisolated struct ProbeCredentials: CatalogCredentials, CustomStringConvertible {
  let credential: CatalogCredential?

  func credential(for source: UUID) throws(CatalogError) -> CatalogCredential? { credential }

  var description: String { credential == nil ? "ProbeCredentials(none)" : "ProbeCredentials(redacted)" }
}

nonisolated protocol CatalogTokenStore: CatalogCredentials {
  func save(_ credential: CatalogCredential, for source: UUID) throws(CatalogError)
  func remove(for source: UUID) throws(CatalogError)
}

extension KeychainCatalogCredentials: CatalogTokenStore {}

typealias CatalogClientFactory = @Sendable (UUID, SourceURL, (any CatalogCredentials)?) throws(CatalogError) -> CatalogClient

nonisolated struct CatalogService: Sendable {
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "catalog")

  static let liveClient: CatalogClientFactory = { source, url, credentials throws(CatalogError) in
    try CatalogClient(source: source, url: url, credentials: credentials)
  }

  let stores: ReaderStores
  let writes: LibraryWrites
  let mirror: CatalogMirror
  let tokens: any CatalogTokenStore
  let updates: (any UpdateService)?
  let makeClient: CatalogClientFactory

  init(
    stores: ReaderStores, writes: LibraryWrites, mirror: CatalogMirror, tokens: any CatalogTokenStore, updates: (any UpdateService)?,
    makeClient: @escaping CatalogClientFactory = CatalogService.liveClient
  ) {
    self.stores = stores
    self.writes = writes
    self.mirror = mirror
    self.tokens = tokens
    self.updates = updates
    self.makeClient = makeClient
  }

  func observeSources() -> AsyncThrowingStream<[CatalogSourceSummary], any Error> {
    stores.main.observeReads { transaction in
      try SourceRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map { CatalogSourceSummary($0.record) }.sorted {
        ($0.name.localizedLowercase, $0.id.uuidString) < ($1.name.localizedLowercase, $1.id.uuidString)
      }
    }
  }

  func sources() async throws -> [CatalogSourceSummary] {
    try await stores.main.read { transaction in
      try SourceRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map { CatalogSourceSummary($0.record) }
    }
  }

  func probe(_ url: SourceURL, token: String?) async throws(CatalogError) -> CatalogIndex {
    let client = try makeClient(UUID(), url, ProbeCredentials(credential: token.map(CatalogCredential.bearer)))
    switch try await client.fetchIndex(validator: nil) {
    case .fetched(let index, _): return index
    case .notModified: throw .unexpectedStatus(304)
    }
  }

  func refresh(_ source: CatalogSourceSummary) async throws -> CatalogRefreshSummary {
    let client = try makeClient(source.id, source.url, tokens)
    let summary = try await CatalogRefresh(client: client, mirror: mirror).run()
    try await writes.markSourceIndexed(source.id)
    return summary
  }

  /// The token needs the source's id, so the source goes first and is removed again when the keychain refuses the token.
  func add(name: String, url: SourceURL, token: String?) async throws -> UUID {
    let id = try await writes.addSource(named: name, at: url)
    guard let token else { return id }
    do {
      try tokens.save(.bearer(token), for: id)
    } catch {
      try? await writes.removeSource(id)
      throw error
    }
    return id
  }

  func rename(_ source: UUID, to name: String) async throws {
    try await writes.renameSource(source, to: name)
  }

  func setToken(_ token: String?, for source: UUID) throws(CatalogError) {
    if let token {
      try tokens.save(.bearer(token), for: source)
    } else {
      try tokens.remove(for: source)
    }
  }

  /// Nil when the keychain cannot be read, as on a build without its entitlement.
  func hasToken(_ source: UUID) -> Bool? {
    do {
      return try tokens.credential(for: source) != nil
    } catch {
      return nil
    }
  }

  /// The cleanup after the record is best effort. Keychain items can't be listed, so a leftover token is found again only through its removed record's id.
  func remove(_ source: UUID) async throws {
    try await writes.removeSource(source)
    do throws(CatalogError) {
      try await mirror.forget(source: source)
    } catch {
      Self.log.error("forgetting a removed source's mirror failed: \(error.code, privacy: .public)")
    }
    do throws(UpdateError) {
      try await updates?.forget(source: source)
    } catch {
      Self.log.error("forgetting a removed source's updates failed: \(error.code, privacy: .public)")
    }
    do throws(CatalogError) {
      try tokens.remove(for: source)
    } catch {
      Self.log.error("removing a removed source's token failed: \(error.code, privacy: .public)")
    }
  }

  func index(of source: UUID) async throws(CatalogError) -> CatalogIndex? {
    try await mirror.state(of: source).index
  }

  func search(_ query: CatalogQuery) async throws(CatalogError) -> [CatalogSearchHit] {
    try await mirror.search(query)
  }

  func browse(_ browse: CatalogBrowse, source: UUID?, limit: Int) async throws(CatalogError) -> [CatalogSearchHit] {
    try await mirror.browse(browse, source: source, limit: limit)
  }

  func tags(source: UUID?, limit: Int) async throws(CatalogError) -> [CatalogTagCount] {
    try await mirror.tags(source: source, limit: limit)
  }

  func entry(_ novel: NovelID, source: UUID) async throws(CatalogError) -> ShardEntry? {
    try await mirror.entry(novel, source: source)
  }

  func manifest(of entry: ShardEntry, source: CatalogSourceSummary) async throws(CatalogError) -> NovelManifest {
    if let cached = try await mirror.manifest(of: entry.id, source: source.id) { return cached.manifest }
    return try await CatalogRefresh(client: try makeClient(source.id, source.url, tokens), mirror: mirror).manifest(of: entry.id, at: entry.novel)
  }

  func fetchFile(_ file: CatalogFile, from source: CatalogSourceSummary, into directory: URL) async throws(CatalogError) -> URL {
    try await makeClient(source.id, source.url, tokens).fetchFile(file, into: directory)
  }
}
