import Foundation
import OSLog
import ReaderCore
import ShadowKeychain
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
  private let typed: BoundCatalogCredential?

  init(_ target: CatalogTarget) {
    typed = target.credential.map { BoundCatalogCredential($0, to: target.url) }
  }

  func credential(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? { try typed?.credential(for: address) }

  var description: String { typed == nil ? "ProbeCredentials(none)" : "ProbeCredentials(redacted)" }
}

nonisolated protocol CatalogCredentialStore: CatalogCredentials {
  func peek(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential?
  func save(_ credential: CatalogCredential, for source: UUID, at address: SourceURL) throws(CatalogError)
  func remove(for source: UUID) throws(CatalogError)
}

extension KeychainCatalogCredentials: CatalogCredentialStore {}

nonisolated enum CredentialState: Equatable, Sendable {
  case absent
  case token
  case keys(region: String)
  case elsewhere
  case damaged
  case unavailable

  init(_ credential: CatalogCredential?) {
    switch credential {
    case nil: self = .absent
    case .bearer: self = .token
    case .s3(_, let region): self = .keys(region: region)
    }
  }

  init(_ error: CatalogError) {
    switch error {
    case .credentialForAnotherAddress: self = .elsewhere
    case .credentials(.decoding): self = .damaged
    default: self = .unavailable
    }
  }

  var isPrivate: Bool {
    switch self {
    case .token, .keys: true
    case .absent, .elsewhere, .damaged, .unavailable: false
    }
  }
}

nonisolated struct CatalogTarget: Equatable, Sendable {
  let url: SourceURL
  let credential: CatalogCredential?
}

typealias CatalogClientFactory = @Sendable (UUID, SourceURL, (any CatalogCredentials)?) throws(CatalogError) -> CatalogClient

nonisolated struct CatalogService: Sendable {
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "catalog")

  static let liveClient: CatalogClientFactory = { source, url, credentials throws(CatalogError) in
    try CatalogClient(source: source, url: url, credentials: credentials)
  }

  let stores: ReaderStores
  let writes: LibraryWrites
  let mirror: CatalogMirror
  let credentials: any CatalogCredentialStore
  let updates: (any UpdateService)?
  let makeClient: CatalogClientFactory

  init(
    stores: ReaderStores, writes: LibraryWrites, mirror: CatalogMirror, credentials: any CatalogCredentialStore, updates: (any UpdateService)?,
    makeClient: @escaping CatalogClientFactory = CatalogService.liveClient
  ) {
    self.stores = stores
    self.writes = writes
    self.mirror = mirror
    self.credentials = credentials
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

  func probe(_ target: CatalogTarget) async throws(CatalogError) -> CatalogIndex {
    let client = try makeClient(UUID(), target.url, ProbeCredentials(target))
    switch try await client.fetchIndex(validator: nil) {
    case .fetched(let index, _): return index
    case .notModified: throw .unexpectedStatus(304)
    }
  }

  func refresh(_ source: CatalogSourceSummary) async throws -> CatalogRefreshSummary {
    let client = try makeClient(source.id, source.url, credentials)
    let summary = try await CatalogRefresh(client: client, mirror: mirror).run()
    try await writes.markSourceIndexed(source.id)
    return summary
  }

  /// The credential needs the source's id, so the source goes first and is removed again when the keychain refuses the credential.
  func add(name: String, target: CatalogTarget) async throws -> UUID {
    let id = try await writes.addSource(named: name, at: target.url)
    guard let credential = target.credential else { return id }
    do {
      try credentials.save(credential, for: id, at: target.url)
    } catch {
      try? await writes.removeSource(id)
      throw error
    }
    return id
  }

  func rename(_ source: UUID, to name: String) async throws {
    try await writes.renameSource(source, to: name)
  }

  func saveCredential(_ credential: CatalogCredential, for source: CatalogSourceSummary) throws(CatalogError) {
    try credentials.save(credential, for: source.id, at: source.url)
  }

  func removeCredential(for source: UUID) throws(CatalogError) {
    try credentials.remove(for: source)
  }

  func credentialState(of source: CatalogSourceSummary) -> CredentialState {
    do {
      return CredentialState(try credentials.peek(for: source.id, at: source.url))
    } catch {
      return CredentialState(error)
    }
  }

  /// The cleanup after the record is best effort. Keychain items can't be listed, so a leftover credential is found again only through its removed record's id.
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
      try credentials.remove(for: source)
    } catch {
      Self.log.error("removing a removed source's credential failed: \(error.code, privacy: .public)")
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
    return try await CatalogRefresh(client: try makeClient(source.id, source.url, credentials), mirror: mirror).manifest(of: entry.id, at: entry.novel)
  }

  func fetchFile(_ file: CatalogFile, from source: CatalogSourceSummary, into directory: URL) async throws(CatalogError) -> URL {
    try await makeClient(source.id, source.url, credentials).fetchFile(file, into: directory)
  }
}
