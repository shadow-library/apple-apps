import CryptoKit
import Foundation
import ReaderCore
import Security
import ShadowKeychain
import ShadowNetworking
import ShadowReading
import ShadowStore
import ShadowTestSupport
import Synchronization

@testable import Reader

nonisolated struct SiteChapter {
  let id: String
  let number: Int
  let text: String
}

nonisolated struct SiteNovel {
  var id: String
  var title: String
  var author: String? = "Ada Vale"
  var genres = [NovelGenre]()
  var tags = ["mystery"]
  var status: ReadingStatus?
  var language = "en"
  var revision = "rev-1"
  var updatedAtMillis: Int64? = 1_796_000_000_000
  var cover: Data?
  var chapters = [SiteChapter(id: "c1", number: 1, text: "It rained."), SiteChapter(id: "c2", number: 2, text: "She climbed.")]

  var folder: String { "novels/\(id)" }
  var manifestPath: String { "\(folder)/novel.json" }

  func with(_ change: (inout SiteNovel) -> Void) -> SiteNovel {
    var copy = self
    change(&copy)
    return copy
  }
}

nonisolated struct CatalogFixtureError: Error {}

nonisolated enum CatalogFixture {
  static func novel(_ text: String) throws -> NovelID {
    guard let novel = NovelID(text) else { throw CatalogFixtureError() }
    return novel
  }

  static func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  static func digest(_ data: Data) throws -> ContentDigest {
    guard let digest = ContentDigest(hex(data)) else { throw CatalogFixtureError() }
    return digest
  }

  static func path(_ text: String) throws -> CatalogPath {
    guard let path = CatalogPath(text) else { throw CatalogFixtureError() }
    return path
  }

  static func chapter(_ text: String) throws -> ChapterID {
    guard let chapter = ChapterID(text) else { throw CatalogFixtureError() }
    return chapter
  }

  static func url(_ text: String = CatalogSite.base) throws -> SourceURL {
    guard let url = SourceURL(text) else { throw CatalogFixtureError() }
    return url
  }

  static func json(_ value: some Encodable) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(value)
  }
}

nonisolated final class CatalogSite: Sendable {
  static let base = "https://catalog.example.org/library/"
  static let firstChange: Int64 = 1_796_000_000_000

  private let routes = SiteRoutes()
  let transport: StubHTTPStreamingTransport

  init() {
    let routes = routes
    transport = StubHTTPStreamingTransport { request in
      let answer = try await routes.answer(request)
      return try StubHTTPStreamingTransport.response(to: request, status: answer.status, headers: answer.headers, steps: answer.body.isEmpty ? [] : [.chunk(answer.body)])
    }
  }

  func answer(under base: String, query: String = "") { routes.state.withLock { $0.bases.append((base, query)) } }

  var authorizations: [String?] { routes.state.withLock { $0.authorizations } }

  func requests(to path: String) -> Int { routes.state.withLock { $0.paths.filter { $0 == path }.count } }

  func setOffline(_ offline: Bool) { routes.state.withLock { $0.isOffline = offline } }

  /// Holds every answer for `path`, even a cancelled request's, until released.
  func hold(_ path: String) { _ = routes.state.withLock { $0.held.insert(path) } }

  func release(_ path: String) { _ = routes.state.withLock { $0.held.remove(path) } }

  func fail(_ path: String, status: Int = 503) {
    routes.state.withLock { $0.routes[path] = SiteRoutes.Route(status: status, body: Data("down".utf8)) }
  }

  func client(source: UUID, url: SourceURL, credentials: (any CatalogCredentials)?) throws(CatalogError) -> CatalogClient {
    try CatalogClient(source: source, url: url, transport: transport, credentials: credentials)
  }

  func entry(_ novel: SiteNovel) throws -> ShardEntry {
    ShardEntry(
      id: try CatalogFixture.novel(novel.id), revision: novel.revision, status: novel.status, title: novel.title, author: novel.author, language: novel.language,
      genres: novel.genres, tags: novel.tags, chapters: novel.chapters.count, updatedAtMillis: novel.updatedAtMillis, cover: try coverPath(novel),
      novel: try CatalogFixture.path(novel.manifestPath))
  }

  func coverPath(_ novel: SiteNovel) throws -> CatalogPath? {
    guard let cover = novel.cover else { return nil }
    return try CatalogFixture.path("\(novel.folder)/images/cover.\(CatalogFixture.hex(cover).prefix(12)).png")
  }

  func manifest(_ novel: SiteNovel) throws -> NovelManifest {
    let chapters = try novel.chapters.map { chapter in
      let data = Data(chapter.text.utf8)
      return NovelManifest.Chapter(
        id: try CatalogFixture.chapter(chapter.id), number: chapter.number, title: "Chapter \(chapter.number)", words: 2, sha256: try CatalogFixture.digest(data),
        bytes: data.count, path: try CatalogFixture.path("\(novel.folder)/chapters/\(chapter.id).\(CatalogFixture.hex(data).prefix(8)).md"))
    }
    var images = [NovelManifest.Image]()
    if let cover = novel.cover, let path = try coverPath(novel) {
      images.append(
        NovelManifest.Image(id: "cover", role: CatalogImageRole(rawValue: "cover"), sha256: try CatalogFixture.digest(cover), bytes: cover.count, path: path))
    }
    return NovelManifest(id: try CatalogFixture.novel(novel.id), revision: novel.revision, chapters: chapters, images: images)
  }

  func publish(_ novels: [SiteNovel], name: String = "Test Catalog", contact: String = "editor@example.org") throws {
    var entries = [ShardEntry]()
    for novel in novels {
      let manifest = try manifest(novel)
      for (chapter, listed) in zip(novel.chapters, manifest.chapters) { serve(listed.path.text, Data(chapter.text.utf8)) }
      if let cover = novel.cover, let path = try coverPath(novel) { serve(path.text, cover) }
      serve(novel.manifestPath, try CatalogFixture.json(manifest), etag: "\"\(novel.revision)\"")
      entries.append(try entry(novel))
      let id = try CatalogFixture.novel(novel.id)
      routes.state.withLock { state in
        guard state.published[novel.id] != novel.revision else { return }
        state.published[novel.id] = novel.revision
        let at = (state.changes.map(\.atMillis).max() ?? Self.firstChange - 1) + 1
        state.changes.append(UpdatesFeed.Change(id: id, revision: novel.revision, chapters: novel.chapters.count, atMillis: at))
      }
    }
    let shardData = try CatalogFixture.json(entries)
    serve("shards/0000.json", shardData)
    let feed = try CatalogFixture.json(UpdatesFeed(changes: routes.state.withLock { $0.changes }))
    serve("updates.json", feed, etag: "\"\(CatalogFixture.hex(feed).prefix(16))\"")
    let shard = CatalogIndex.Shard(path: try CatalogFixture.path("shards/0000.json"), count: entries.count, bytes: shardData.count, sha256: try CatalogFixture.digest(shardData))
    let index = try CatalogFixture.json(
      CatalogIndex(
        name: name, contact: contact, updatedAtMillis: Self.firstChange, count: entries.count, shards: [shard], updates: try CatalogFixture.path("updates.json")))
    serve("index.json", index, etag: "\"\(CatalogFixture.hex(index).prefix(16))\"")
  }

  private func serve(_ path: String, _ body: Data, etag: String? = nil) {
    routes.state.withLock { $0.routes[path] = SiteRoutes.Route(body: body, etag: etag) }
  }
}

nonisolated private final class SiteRoutes: Sendable {
  struct Route {
    var status = 200
    var body = Data()
    var etag: String?
  }

  struct State {
    var routes: [String: Route] = [:]
    var changes: [UpdatesFeed.Change] = []
    var published: [String: String] = [:]
    var isOffline = false
    var authorizations: [String?] = []
    var paths: [String] = []
    var bases = [(base: CatalogSite.base, query: "")]
    var held: Set<String> = []
  }

  let state = Mutex(State())

  func answer(_ request: URLRequest) async throws -> (status: Int, body: Data, headers: [String: String]) {
    let text = request.url?.absoluteString ?? ""
    let served = state.withLock { $0.bases }.first { text.hasPrefix($0.base) && text.hasSuffix($0.query) }
    let path = served.map { String(text.dropFirst($0.base.count).dropLast($0.query.count)) } ?? text
    let found = try state.withLock { state throws -> Route? in
      if state.isOffline { throw URLError(.notConnectedToInternet) }
      state.authorizations.append(request.value(forHTTPHeaderField: "Authorization"))
      state.paths.append(path)
      return state.routes[path]
    }
    while state.withLock({ $0.held.contains(path) }) { try? await Task.sleep(for: .milliseconds(2)) }
    guard let found else { return (404, Data("missing".utf8), [:]) }
    var headers = [String: String]()
    if let etag = found.etag {
      headers["ETag"] = etag
      if request.value(forHTTPHeaderField: "If-None-Match") == etag { return (304, Data(), headers) }
    }
    return (found.status, found.body, headers)
  }
}

nonisolated final class MemoryCredentials: CatalogCredentialStore, CustomStringConvertible {
  private let credentials = Mutex<[UUID: (credential: CatalogCredential, address: SourceURL)]>([:])
  private let refusesSaving = Mutex(false)
  private let refusesRemoving = Mutex(false)
  private let failsReading = Mutex<CatalogError?>(nil)

  var failsSaving: Bool {
    get { refusesSaving.withLock { $0 } }
    set { refusesSaving.withLock { $0 = newValue } }
  }

  var failsRemoving: Bool {
    get { refusesRemoving.withLock { $0 } }
    set { refusesRemoving.withLock { $0 = newValue } }
  }

  var readingFailure: CatalogError? {
    get { failsReading.withLock { $0 } }
    set { failsReading.withLock { $0 = newValue } }
  }

  var stored: [UUID: CatalogCredential] { credentials.withLock { $0.mapValues(\.credential) } }
  var addresses: [UUID: SourceURL] { credentials.withLock { $0.mapValues(\.address) } }

  func credential(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? { try peek(for: source, at: address) }

  func peek(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? {
    if let readingFailure { throw readingFailure }
    guard let saved = credentials.withLock({ $0[source] }) else { return nil }
    return try BoundCatalogCredential(saved.credential, to: saved.address).credential(for: address)
  }

  func save(_ credential: CatalogCredential, for source: UUID, at address: SourceURL) throws(CatalogError) {
    if failsSaving { throw .invalidToken }
    credentials.withLock { $0[source] = (credential, address) }
  }

  func remove(for source: UUID) throws(CatalogError) {
    if failsRemoving { throw .credentials(.unexpectedStatus(errSecInteractionNotAllowed)) }
    _ = credentials.withLock { $0.removeValue(forKey: source) }
  }

  var description: String { "MemoryCredentials(\(stored.count))" }
}

nonisolated struct FixedConditions: DeviceConditionsProvider {
  var conditions = DeviceConditions()

  func current() async -> DeviceConditions { conditions }
}

/// Catalog downloads answered by the stub site, as the app's foreground transport answers them from the network.
nonisolated struct SiteDownloads: DownloadTransport {
  let transport: StubHTTPStreamingTransport

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await transport.stream(request) }
}

/// Wraps the real engine; `apply` is scripted per novel: a failure, a wait for cancellation, or the engine's own apply, with an optional step after it
/// returns. The engine downloads from the stub site (`SiteDownloads`).
nonisolated final class ScriptedUpdates: UpdateService {
  enum Script: Sendable {
    case fail(UpdateError)
    case waitForCancel
    case forward
    case forwardThen(@Sendable () async -> Void)
  }

  let engine: UpdateEngine
  private let scripts: Mutex<[NovelID: Script]>
  private let log = Mutex<(applied: [NovelID], planned: [NovelID], forgotten: [NovelID])>(([], [], []))
  private let listFailures = Mutex(0)
  private let started: AsyncStream<NovelID>.Continuation
  let starts: AsyncStream<NovelID>

  init(engine: UpdateEngine, scripts: [NovelID: Script] = [:]) {
    self.engine = engine
    self.scripts = Mutex(scripts)
    (starts, started) = AsyncStream<NovelID>.makeStream()
  }

  var applied: [NovelID] { log.withLock { $0.applied } }
  var planned: [NovelID] { log.withLock { $0.planned } }
  var forgotten: [NovelID] { log.withLock { $0.forgotten } }

  func script(_ novel: NovelID, _ script: Script) { scripts.withLock { $0[novel] = script } }

  func failList(times: Int) { listFailures.withLock { $0 = times } }

  func observeList() -> AsyncThrowingStream<UpdatesList, any Error> {
    let fails = listFailures.withLock { remaining in
      defer { remaining = max(0, remaining - 1) }
      return remaining > 0
    }
    guard fails else { return engine.observeList() }
    return AsyncThrowingStream { $0.finish(throwing: UpdateError.folderUnavailable) }
  }

  func check(sources: Set<UUID>?) async throws(UpdateError) -> UpdateCheckReport { try await engine.check(sources: sources) }

  func update(for novel: NovelID, from source: UUID?) async throws(UpdateError) -> AvailableUpdate {
    log.withLock { $0.planned.append(novel) }
    return try await engine.update(for: novel, from: source)
  }

  func apply(_ update: AvailableUpdate, progress: @escaping @Sendable (UpdateProgress) -> Void) async throws(UpdateError) -> UpdateOutcome {
    log.withLock { $0.applied.append(update.novel) }
    started.yield(update.novel)
    let script = scripts.withLock({ $0[update.novel] }) ?? .fail(.downloadMissing)
    switch script {
    case .forward:
      return try await engine.apply(update, progress: progress)
    case .forwardThen(let after):
      let outcome = try await engine.apply(update, progress: progress)
      await after()
      return outcome
    case .fail, .waitForCancel: break
    }
    progress(.started(update.novel, files: 1, bytes: 10))
    progress(.downloading(update.novel, received: 5, total: 10))
    switch script {
    case .fail(let error): throw error
    case .waitForCancel:
      while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
      throw .cancelled
    case .forward, .forwardThen: throw .cancelled
    }
  }

  func dueSources(policy: UpdatePolicy, now: Date, conditions: DeviceConditions) async throws(UpdateError) -> Set<UUID> {
    try await engine.dueSources(policy: policy, now: now, conditions: conditions)
  }

  func follow(_ entry: ShardEntry, from source: UUID) async throws(UpdateError) { try await engine.follow(entry, from: source) }

  func forget(source: UUID) async throws(UpdateError) { try await engine.forget(source: source) }

  func forget(novel: NovelID) async throws(UpdateError) {
    log.withLock { $0.forgotten.append(novel) }
    try await engine.forget(novel: novel)
  }
}

/// Records each outcome handed over for indexing, and whether the task running it was already cancelled, which would make `ChapterIndexer` drop it.
nonisolated final class RecordingIndexing: UpdateSideEffects {
  struct Call: Equatable {
    let novel: NovelID
    let imported: Bool
    let wasCancelled: Bool
  }

  private let log = Mutex<[Call]>([])

  var calls: [Call] { log.withLock { $0 } }

  func indexed(_ outcome: UpdateOutcome) async {
    let call = Call(novel: outcome.novel, imported: outcome.imported != nil, wasCancelled: Task.isCancelled)
    log.withLock { $0.append(call) }
  }
}

@MainActor
final class CatalogHarness {
  nonisolated static let now = Date(timeIntervalSince1970: 1_796_600_000)

  let base: LibraryHarness
  let site = CatalogSite()
  let credentials = MemoryCredentials()
  let library: ReaderLibrary

  init() throws {
    base = try LibraryHarness()
    library = base.library()
  }

  func tearDown() { base.tearDown() }

  var stores: ReaderStores { base.stores }
  var mirror: CatalogMirror { CatalogMirror(store: stores.content) }

  func engine(at instant: Date = CatalogHarness.now) -> UpdateEngine {
    UpdateEngine(
      stores: stores, mirror: mirror, directory: base.root.appending(path: "downloads", directoryHint: .isDirectory), transport: site.transport,
      downloads: SiteDownloads(transport: site.transport), credentials: credentials,
      clock: { instant })
  }

  func service(updates: (any UpdateService)? = nil) -> CatalogService {
    let site = site
    return CatalogService(
      stores: stores, writes: library.writes, mirror: mirror, credentials: credentials, updates: updates,
      makeClient: { source, url, credentials throws(CatalogError) in try site.client(source: source, url: url, credentials: credentials) })
  }

  func addSource(named name: String = "Test Catalog", at url: String = CatalogSite.base) async throws -> UUID {
    try await library.writes.addSource(named: name, at: try CatalogFixture.url(url))
  }

  func browseContext(
    updates: (any UpdateService)? = nil, conditions: DeviceConditions = DeviceConditions(), settings: (any ReaderSettingsStore)? = nil,
    sideEffects: any UpdateSideEffects = NoUpdateSideEffects(), library: ReaderLibrary? = nil, clock: @escaping @Sendable () -> Date = { CatalogHarness.now }
  ) -> BrowseContext {
    let updates = updates ?? engine()
    let service = service(updates: updates)
    return BrowseContext(
      catalog: service, library: library ?? self.library, fetcher: CatalogContentFetcher(service: service, updates: updates, sideEffects: sideEffects),
      conditions: FixedConditions(conditions: conditions), settings: settings ?? MemorySettings(), clock: clock)
  }

  /// As a change that arrives by sync.
  func moveSource(_ source: UUID, to address: String) async throws {
    let url = try CatalogFixture.url(address)
    _ = try await stores.main.write { transaction in try SourceRecord.edit(id: source, in: &transaction) { $0.url = url } }
  }

  func summary(_ source: UUID) async throws -> CatalogSourceSummary {
    guard let summary = try await service().sources().first(where: { $0.id == source }) else { throw LibraryFixtureError() }
    return summary
  }

  /// As another device's download arrives by sync, leaving this device's update ledger empty.
  func importDirectly(_ novel: SiteNovel) async throws {
    try await base.add(
      try LibraryHarness.package(
        novel: novel.id, revision: novel.revision, title: novel.title, author: novel.author, tags: novel.tags,
        chapters: novel.chapters.map { FixtureChapter(id: $0.id, number: $0.number, title: "Chapter \($0.number)", text: $0.text) }))
  }

  func availableUpdates(
    _ novels: [SiteNovel], source: UUID, engine: UpdateEngine, revise: (SiteNovel) -> SiteNovel = CatalogHarness.revised
  ) async throws {
    try site.publish(novels)
    for novel in novels {
      try await engine.follow(try site.entry(novel), from: source)
      try await importDirectly(novel)
    }
    try site.publish(novels.map(revise))
  }

  /// A revision that drops the last chapter, so applying it imports without downloading anything.
  nonisolated static func trimmed(_ novel: SiteNovel) -> SiteNovel {
    novel.with {
      $0.revision = "rev-2"
      $0.chapters.removeLast()
    }
  }

  nonisolated static func revised(_ novel: SiteNovel) -> SiteNovel {
    novel.with {
      $0.revision = "rev-2"
      $0.chapters.append(SiteChapter(id: "c3", number: 3, text: "The door opened."))
    }
  }
}
