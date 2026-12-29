import Foundation
import GRDB
import ShadowNetworking
import ShadowReading
import ShadowStore
import ShadowSync

enum UpdateStage: Sendable, Equatable {
  case downloaded
  case blobsStored
  case contentSwapped
  case workSettled
}

struct FollowedWork: Sendable {
  let record: WorkRecord
  let source: UUID
  /// The live book's revision, double optional: nil when nothing of the novel is stored on this device.
  let stored: String??

  var novel: NovelID { record.novel }
  var key: WorkKey { WorkKey(source: source, novel: record.novel) }
  var storedRevision: String? { stored ?? nil }
}

struct FollowedLibrary: Sendable {
  let works: [FollowedWork]
  let sources: [UUID: SourceRecord]

  var onDevice: [FollowedWork] { works.filter { $0.stored != nil && sources[$0.source] != nil } }
}

struct UpdateCandidate: Sendable {
  let work: FollowedWork
  let manifest: NovelManifest
  let entry: ShardEntry?
}

public actor UpdateEngine {
  let stores: ReaderStores
  let mirror: CatalogMirror
  let ledger: UpdateLedger
  let planner: UpdatePlanner
  private let importer: ContentImporter
  private let directory: URL
  private let transport: any HTTPStreamingTransport
  private let downloads: any DownloadTransport
  private let credentials: (any CatalogCredentials)?
  private let space: (any StorageSpace)?
  private let clock: LibraryClock
  private let pacer: GitHubPacer
  private let checkpoint: @Sendable (UpdateStage) async throws(UpdateError) -> Void
  private var running = Set<NovelID>()
  private(set) var activity = [NovelID: UpdateActivity]()
  private var observers = [UUID: AsyncStream<Void>.Continuation]()
  private var signalled = [NovelID: ContinuousClock.Instant]()
  private(set) var activitySignals = 0
  var listBuilds = 0
  static let activityInterval = Duration.milliseconds(250)
  /// Chapter and image listings of the content store; record keys are hashed, so each one reads every novel's rows.
  private(set) var contentScans = 0

  /// `directory` holds downloads in flight, kept across launches so a cut-short update resumes; the ledger lives in the content store.
  public init(
    stores: ReaderStores, mirror: CatalogMirror, directory: URL, transport: any HTTPStreamingTransport = CatalogClient.defaultTransport(),
    downloads: any DownloadTransport = CatalogDownloader.defaultTransport(), credentials: (any CatalogCredentials)? = nil, space: (any StorageSpace)? = nil,
    limits: ImportLimits = .standard, clock: @escaping LibraryClock = { Date() }
  ) {
    self.init(
      stores: stores, mirror: mirror, directory: directory, transport: transport, downloads: downloads, credentials: credentials, space: space, limits: limits,
      clock: clock, pacer: .shared
    ) { _ async throws(UpdateError) in }
  }

  init(
    stores: ReaderStores, mirror: CatalogMirror, directory: URL, transport: any HTTPStreamingTransport, downloads: any DownloadTransport,
    credentials: (any CatalogCredentials)?, space: (any StorageSpace)?, limits: ImportLimits, clock: @escaping LibraryClock,
    pacer: GitHubPacer, checkpoint: @escaping @Sendable (UpdateStage) async throws(UpdateError) -> Void
  ) {
    self.stores = stores
    self.mirror = mirror
    self.directory = directory
    self.transport = transport
    self.downloads = downloads
    self.credentials = credentials
    self.space = space
    self.clock = clock
    self.pacer = pacer
    self.checkpoint = checkpoint
    ledger = UpdateLedger(store: stores.content)
    planner = UpdatePlanner(stores: stores, limits: limits)
    importer = ContentImporter(stores: stores, limits: limits) { stage async throws(ContentWriteError) in
      do {
        try await checkpoint(stage == .blobsStored ? .blobsStored : .contentSwapped)
      } catch {
        throw .store(.aborted(error))
      }
    }
  }

  /// Checks every source a followed novel on this device comes from, or only `sources`. A source that cannot be reached, or one novel whose manifest
  /// fails, is reported and stops nothing else; a source's `checkedThrough` moves only once every manifest its check planned was fetched or is gone.
  public func check(sources wanted: Set<UUID>? = nil) async throws(UpdateError) -> UpdateCheckReport {
    let library = try await followedLibrary()
    try await sweep(keeping: library)
    let snapshot = try await ledger.snapshot()
    var available = [AvailableUpdate]()
    var fresh = [AvailableUpdate]()
    var failures = [UpdateFailure]()
    var checked = Set<UUID>()
    let grouped = Dictionary(grouping: library.works.filter { $0.stored != nil }, by: \.source)
    for sourceID in grouped.keys.sorted(by: { $0.uuidString < $1.uuidString }) where wanted?.contains(sourceID) ?? true {
      if Task.isCancelled { throw .cancelled }
      let group = grouped[sourceID] ?? []
      guard let source = library.sources[sourceID] else {
        failures += group.map { UpdateFailure(source: sourceID, novel: $0.novel, error: .sourceNotFound(sourceID)) }
        continue
      }
      do {
        let result = try await checkSource(source, works: group, snapshot: snapshot)
        available += result.available
        fresh += result.fresh
        failures += result.failures
        checked.insert(sourceID)
      } catch {
        if error.isCancellation { throw .cancelled }
        failures.append(UpdateFailure(source: sourceID, novel: nil, error: error))
        try await ledger.recordSourceFailure(sourceID, code: error.code, at: clock())
      }
    }
    return UpdateCheckReport(available: available, fresh: fresh, failures: failures, checkedSources: checked)
  }

  /// Plans one novel against its catalog's current manifest, whether stored on this device or not; a novel with nothing stored plans a first download,
  /// and one whose stored revision this catalog never named plans replacing it (``AvailableUpdate/replacesLocalRevision``).
  public func update(for novel: NovelID, from source: UUID? = nil) async throws(UpdateError) -> AvailableUpdate {
    let work = try await work(novel)
    guard let sourceID = source ?? work?.source?.source else { throw .notInLibrary(novel) }
    let record = try await liveSource(sourceID)
    let refresh = CatalogRefresh(client: try client(for: record), mirror: mirror)
    var entry = try await mirrored { () async throws(CatalogError) in try await mirror.entry(novel, source: sourceID) }
    if entry == nil, work?.source?.path == nil {
      _ = try await mirrored { () async throws(CatalogError) in try await refresh.run() }
      entry = try await mirrored { () async throws(CatalogError) in try await mirror.entry(novel, source: sourceID) }
    }
    let path = try manifestPath(novel, entry: entry, work: work)
    let manifest = try await mirrored { () async throws(CatalogError) in try await refresh.manifest(of: novel, at: path) }
    let content = try await contents(of: [novel])[novel] ?? ContentState(book: nil, chapters: [], images: [])
    let row = try await ledger.snapshot().row(sourceID, novel)
    let stored = content.storedRevision
    let replaces = Self.names(stored, manifest: manifest, row: row)
    try await ledger.recordPlan(source: sourceID, novel: novel, plan: LedgerPlan(revision: manifest.revision, from: stored, replaces: replaces))
    let basis = PlanningBasis(
      content: content, work: work, heldCover: try await planner.heldCover(content), skipped: row.skippedImages, replacesLocalRevision: !replaces)
    return planner.blueprint(source: sourceID, manifest: manifest, entry: entry, basis: basis).update
  }

  /// A source that failed is tried again only after its back-off (``UpdateSourceStatus/retryAfter``), whatever the schedule says.
  public func dueSources(policy: UpdatePolicy, now: Date, conditions: DeviceConditions) async throws(UpdateError) -> Set<UUID> {
    guard policy.permitsAutomaticWork(conditions) else { return [] }
    let library = try await followedLibrary()
    let statuses = try await ledger.snapshot().sources
    return Set(
      library.onDevice.map(\.source).filter { source in
        let status = statuses[source]
        if status?.failureCode != nil, let retry = status?.retryAfter { return now >= retry }
        return policy.shouldAutoCheck(now: now, lastChecked: status?.checkedAt)
      })
  }

  public func sourceStatuses() async throws(UpdateError) -> [UpdateSourceStatus] {
    try await ledger.snapshot().sources.values.sorted { $0.source.uuidString < $1.source.uuidString }
  }

  public func workStatuses() async throws(UpdateError) -> [UpdateWorkStatus] {
    try await ledger.snapshot().works.map { key, row in
      UpdateWorkStatus(source: key.source, novel: key.novel, failureCode: row.failure, failedAt: row.failedAt, updatedFromSourceAt: row.appliedAt)
    }.sorted { ($0.novel, $0.source.uuidString) < ($1.novel, $1.source.uuidString) }
  }

  /// Brings the novel up to the manifest `update` was planned from, planned again against what is stored now. The download stops when the caller is
  /// cancelled, keeping finished and partial files to resume; once the import has begun the update runs to the end and reports how it ended.
  @discardableResult
  public func apply(_ update: AvailableUpdate, progress: @escaping @Sendable (UpdateProgress) -> Void = { _ in }) async throws(UpdateError) -> UpdateOutcome {
    let novel = update.novel
    guard running.insert(novel).inserted else { throw .alreadyRunning(novel) }
    setActivity(.preparing, of: novel)
    defer {
      running.remove(novel)
      setActivity(nil, of: novel)
    }
    do {
      let outcome = try await applying(update, progress: progress)
      progress(.applied(outcome))
      return outcome
    } catch {
      if !error.isCancellation { try? await ledger.recordFailure(source: update.source, novel: novel, code: error.code, at: clock()) }
      progress(.failed(novel, error))
      throw error
    }
  }

  /// Applies each update in turn; one that fails is reported and the next goes on. Ending the stream early cancels the update under way.
  public nonisolated func applying(_ updates: [AvailableUpdate]) -> AsyncStream<UpdateProgress> {
    let (events, continuation) = AsyncStream<UpdateProgress>.makeStream()
    let work = Task {
      for update in updates {
        if Task.isCancelled { break }
        _ = try? await self.apply(update) { continuation.yield($0) }
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in work.cancel() }
    return events
  }

  /// Adds the catalog novel to the library as followed, or follows the novel already there and links it to this source; nothing is downloaded.
  public func follow(_ entry: ShardEntry, from source: UUID) async throws(UpdateError) {
    _ = try await liveSource(source)
    let novel = entry.id
    if try await work(novel, includingRemoved: true)?.isRemoved == true {
      do {
        try await LibraryWrites(stores: stores, clock: clock).restoreToLibrary(novel)
      } catch {
        throw .library(error)
      }
    }
    let now = clock().epochMillis
    let link = WorkSource(source: source, path: entry.novel.text)
    let tags = entry.tags.prefix(planner.limits.tags).map { planner.trimmed($0, .tag) }
    let title = planner.trimmed(entry.title, .title)
    let author = entry.author.map { planner.trimmed($0, .author) }
    try await writeMain { transaction in
      let key = ReaderKey.work(novel)
      switch try WorkRecord.read(key: key, in: transaction) {
      case .absent:
        try WorkRecord(
          novel: novel, title: title, author: author, contentKind: ReaderChoice(rawValue: entry.kind.rawValue),
          publicationStatus: entry.status.map { ReaderChoice(rawValue: $0.rawValue) }, chapterCount: entry.chapters, plannedChapters: entry.plannedChapters,
          tags: Array(tags), source: link, followed: true
        ).create(in: &transaction)
      case .readable:
        try WorkRecord.edit(key: key, in: &transaction) { work in
          work.followed = true
          work.source = link
        }
      case .unreadable(let reason):
        throw ReaderRecordError.unreadable(key.ref, reason)
      }
      if try ReadingStatusRecord.read(key: .status(novel), in: transaction).entry == nil {
        try ReadingStatusRecord(novel: novel, addedAtMillis: now).create(in: &transaction)
      }
    }
  }

  public func forget(source: UUID) async throws(UpdateError) {
    try await ledger.forget(source: source)
    try? FileManager.default.removeItem(at: folder(of: source))
  }

  public func forget(novel: NovelID) async throws(UpdateError) {
    try await ledger.forget(novel: novel)
    for source in subfolders(of: directory) { try? FileManager.default.removeItem(at: source.appending(path: Self.folderName(of: novel), directoryHint: .isDirectory)) }
  }

  public func forgetSources(keeping live: Set<UUID>) async throws(UpdateError) {
    try await ledger.forgetSources(keeping: live)
    let kept = Set(live.map { $0.uuidString.lowercased() })
    for folder in subfolders(of: directory) where !kept.contains(folder.lastPathComponent) { try? FileManager.default.removeItem(at: folder) }
  }

  /// For the write that removes a source from the content store's side; the downloads folder is cleared by ``forget(source:)``.
  public static func forget(source: UUID, in database: Database) throws(StoreError) {
    do {
      try UpdateTables.forget(source: source, in: database)
    } catch {
      throw StoreError.aborted(error)
    }
  }

  private struct SourceCheck {
    let available: [AvailableUpdate]
    let fresh: [AvailableUpdate]
    let failures: [UpdateFailure]
  }

  /// A manifest missing because the catalog was published again meanwhile starts the check over once; if that happens again, the check is held back.
  private func checkSource(
    _ source: SourceRecord, works: [FollowedWork], snapshot: UpdateLedgerSnapshot, startsOver: Bool = true
  ) async throws(UpdateError) -> SourceCheck {
    let client = try client(for: source)
    let refresh = CatalogRefresh(client: client, mirror: mirror)
    _ = try await mirrored { () async throws(CatalogError) in try await refresh.run() }
    let feed = try await mirrored { () async throws(CatalogError) in try await refresh.updates() }
    let state = try await mirrored { () async throws(CatalogError) in try await mirror.state(of: source.id) }
    let decision = UpdatesCheck.changed(
      followed: works.map { FollowedNovel(id: $0.novel, revision: $0.storedRevision) }, feed: feed, checkedThrough: snapshot.sources[source.id]?.checkedThrough,
      indexUpdatedAtMillis: state.index?.updatedAtMillis ?? 0)
    let latest = feed?.latestRevisions() ?? [:]
    let byNovel = Dictionary(works.map { ($0.novel, $0) }) { first, _ in first }
    let named = Self.named(in: feed, for: Set(byNovel.keys))
    var seen = named
    var sightings = [NovelID: StoredSighting]()
    for work in works { sightings[work.novel] = StoredSighting(revision: work.storedRevision, through: decision.checkedThrough) }
    var fetch = decision.fetch
    var upToDate = [NovelID]()
    for novel in decision.upToDate {
      guard let work = byNovel[novel] else { continue }
      let verified = latest[novel] != nil || snapshot.row(source.id, novel).plan?.verifies(work.storedRevision) == true
      if verified { upToDate.append(novel) } else { fetch.append(novel) }
    }
    var candidates = [UpdateCandidate]()
    var failures = [UpdateFailure]()
    var results = [NovelID: String?]()
    var plans = [NovelID: LedgerPlan]()
    var blocked = false
    for novel in fetch {
      if Task.isCancelled { throw .cancelled }
      guard let work = byNovel[novel] else { continue }
      do {
        let entry = try await mirrored { () async throws(CatalogError) in try await mirror.entry(novel, source: source.id) }
        let path = try manifestPath(novel, entry: entry, work: work.record)
        let manifest = try await mirrored { () async throws(CatalogError) in try await refresh.manifest(of: novel, at: path) }
        results[novel] = .some(nil)
        seen[novel, default: []].append(manifest.revision)
        if let newest = latest[novel], newest.revision != manifest.revision { continue }
        let stored = work.storedRevision
        let replaces = Self.replaces(
          stored, with: manifest, row: snapshot.row(source.id, novel), named: named[novel] ?? [], newest: latest[novel])
        plans[novel] = LedgerPlan(revision: manifest.revision, from: stored, replaces: replaces)
        guard replaces else { continue }
        if stored == manifest.revision, work.record.revision == manifest.revision { continue }
        candidates.append(UpdateCandidate(work: work, manifest: manifest, entry: entry))
      } catch {
        if error.isCancellation { throw .cancelled }
        var isSuperseded = false
        if case .catalog(.notFound) = error, client.origin.hidesLostAccess {
          isSuperseded = try await mirrored { () async throws(CatalogError) in try await !client.stillServes(state.index, validator: state.indexValidator) }
        }
        if isSuperseded, startsOver { return try await checkSource(source, works: works, snapshot: snapshot, startsOver: false) }
        if isSuperseded || error.holdsBackCheck { blocked = true }
        let reported: UpdateError = error.isGone && !isSuperseded ? .notInCatalog(novel) : error
        failures.append(UpdateFailure(source: source.id, novel: novel, error: reported))
        results[novel] = .some(reported.code)
      }
    }
    for novel in upToDate {
      guard let work = byNovel[novel] else { continue }
      let newest = latest[novel]?.revision
      if let newest { plans[novel] = LedgerPlan(revision: newest, from: work.storedRevision, replaces: true) }
      if let candidate = try await cachedCandidate(work, newest: newest, row: snapshot.row(source.id, novel)) { candidates.append(candidate) }
    }
    var available = [AvailableUpdate]()
    for blueprint in try await blueprints(candidates, snapshot: snapshot) {
      let update = blueprint.update
      if let limit = update.limitExceeded {
        failures.append(UpdateFailure(source: source.id, novel: update.novel, error: .exceedsLimit(limit)))
        results[update.novel] = .some(UpdateError.exceedsLimit(limit).code)
      } else if update.hasChanges {
        available.append(update)
      }
    }
    let reported = Dictionary(available.map { ($0.novel, $0.revision) }) { first, _ in first }
    let fresh = try await ledger.finishCheck(
      source: source.id, at: clock(), checkedThrough: blocked ? nil : decision.checkedThrough,
      results: results.map { WorkCheckResult(novel: $0.key, failure: $0.value) }, seen: seen, plans: plans, sightings: sightings, reporting: reported)
    return SourceCheck(available: available, fresh: available.filter { fresh.contains($0.novel) }, failures: failures)
  }

  /// The mirror's manifest is planned from only while it is the newest revision known: the feed's, or else the one the last plan aimed at, and then only
  /// while the stored revision is the one that plan aims at or one it was judged to replace. A revision synced or imported since is never rolled back.
  func cachedCandidate(_ work: FollowedWork, newest: String?, row: WorkLedgerRow) async throws(UpdateError) -> UpdateCandidate? {
    let stored = work.storedRevision
    let target: String
    if let newest {
      guard newest == stored else { return nil }
      target = newest
    } else {
      guard let plan = row.plan, plan.revision == stored || (plan.from == stored && plan.replaces) else { return nil }
      target = plan.revision
    }
    if stored == target, work.record.revision == target { return nil }
    let novel = work.novel
    let copy = try await mirrored { () async throws(CatalogError) in try await mirror.manifest(of: novel, source: work.source) }
    guard let copy, copy.manifest.revision == target else { return nil }
    let entry = try await mirrored { () async throws(CatalogError) in try await mirror.entry(novel, source: work.source) }
    return UpdateCandidate(work: work, manifest: copy.manifest, entry: entry)
  }

  func blueprints(_ candidates: [UpdateCandidate], snapshot: UpdateLedgerSnapshot) async throws(UpdateError) -> [UpdateBlueprint] {
    let states = try await contents(of: Set(candidates.map(\.work.novel)))
    var blueprints = [UpdateBlueprint]()
    for candidate in candidates {
      let work = candidate.work
      let content = states[work.novel] ?? ContentState(book: nil, chapters: [], images: [])
      let basis = PlanningBasis(
        content: content, work: work.record, heldCover: try await planner.heldCover(content), skipped: snapshot.row(work.source, work.novel).skippedImages,
        replacesLocalRevision: false)
      blueprints.append(planner.blueprint(source: work.source, manifest: candidate.manifest, entry: candidate.entry, basis: basis))
    }
    return blueprints
  }

  func contents(of novels: Set<NovelID>) async throws(UpdateError) -> [NovelID: ContentState] {
    guard !novels.isEmpty else { return [:] }
    contentScans += 1
    return try await planner.contents(of: novels)
  }

  private func applying(_ update: AvailableUpdate, progress: @escaping @Sendable (UpdateProgress) -> Void) async throws(UpdateError) -> UpdateOutcome {
    let novel = update.novel
    let source = try await liveSource(update.source)
    let client = try client(for: source)
    let row = try await ledger.snapshot().row(update.source, novel)
    let content = try await contents(of: [novel])[novel] ?? ContentState(book: nil, chapters: [], images: [])
    let basis = PlanningBasis(
      content: content, work: try await work(novel), heldCover: try await planner.heldCover(content), skipped: row.skippedImages,
      replacesLocalRevision: update.replacesLocalRevision)
    var blueprint = planner.blueprint(source: update.source, manifest: update.manifest, entry: update.entry, basis: basis)
    let folder = folder(of: update.source).appending(path: Self.folderName(of: novel), directoryHint: .isDirectory)
    if let limit = blueprint.update.limitExceeded { throw .exceedsLimit(limit) }
    guard blueprint.update.hasChanges else {
      try await ledger.recordApplied(source: update.source, novel: novel, revision: update.revision, isFollowed: basis.work?.followed == true, skipped: [], at: clock())
      try? FileManager.default.removeItem(at: folder)
      return UpdateOutcome(novel: novel, revision: update.revision, imported: nil, requestedFiles: 0, usedBundle: false, skippedImages: 0, anchors: AnchorReport())
    }
    let covers = await readableCovers(&blueprint)
    if let limit = blueprint.limitAfterCovers { throw .exceedsLimit(limit) }
    let files = blueprint.files
    progress(.started(novel, files: files.count, bytes: blueprint.downloadBytes))
    try preflight(blueprint.spaceNeeded, at: folder)
    let downloaded = try await download(files, client: client, into: folder, novel: novel, total: blueprint.downloadBytes, progress: progress)
    try await checkpoint(.downloaded)

    let built: UpdatePackage.Built
    if blueprint.usesBundle, let bundle = blueprint.update.bundle {
      guard let url = downloaded[bundle.sha256] else { throw .downloadMissing }
      let package: ReadingPackage
      do {
        package = try await NovelFileReader.load(contentsOf: url)
      } catch {
        throw .bundle(error)
      }
      guard package.novel == novel else { throw .bundleMismatch(expected: novel, found: package.novel) }
      built = UpdatePackage.Built(package: package, skipped: [])
    } else {
      built = try UpdatePackage.build(blueprint, files: downloaded, covers: covers, planner: planner)
    }
    if Task.isCancelled { throw .cancelled }

    progress(.applying(novel))
    setActivity(.applying, of: novel)
    let shielded = Task { await self.finish(built, blueprint: blueprint, folder: folder, requestedFiles: files.count) }
    return try await shielded.value.get()
  }

  /// Runs from the import to the end in a task the caller's cancellation does not reach, so an update whose content was swapped is reported as applied.
  private func finish(_ built: UpdatePackage.Built, blueprint: UpdateBlueprint, folder: URL, requestedFiles: Int) async -> Result<UpdateOutcome, UpdateError> {
    let update = blueprint.update
    do throws(UpdateError) {
      let imported = try await importWhole(built.package, basedOn: update.storedRevision)
      try await link(update.novel, to: update.source, path: update.entry?.novel.text)
      try await checkpoint(.workSettled)
      let isFollowed = try await work(update.novel)?.followed == true
      try await ledger.recordApplied(
        source: update.source, novel: update.novel, revision: imported.revision, isFollowed: isFollowed, skipped: built.skipped, at: clock())
      try? FileManager.default.removeItem(at: folder)
      let anchors = await AnchorSurvey.survey(update.novel, revised: blueprint.revised, in: stores)
      return .success(
        UpdateOutcome(
          novel: update.novel, revision: imported.revision, imported: imported, requestedFiles: requestedFiles, usedBundle: blueprint.usesBundle,
          skippedImages: built.skipped.count, anchors: anchors))
    } catch {
      return .failure(error)
    }
  }

  /// The plan was made against `stored`; content that changed since, by sync or another import, is never replaced by it.
  private func importWhole(_ package: ReadingPackage, basedOn stored: String?) async throws(UpdateError) -> ImportOutcome {
    do throws(ContentWriteError) {
      let preview = try await importer.preview(package)
      guard preview.basis.storedRevision == stored else { throw .previewOutdated }
      return try await importer.apply(package, preview: preview)
    } catch {
      throw UpdateError(error)
    }
  }

  private func download(
    _ files: [CatalogFile], client: CatalogClient, into folder: URL, novel: NovelID, total: Int, progress: @Sendable (UpdateProgress) -> Void
  ) async throws(UpdateError) -> [ContentDigest: URL] {
    guard !files.isEmpty else { return [:] }
    let downloader = CatalogDownloader(client: client, transport: downloads, directory: folder)
    var kept = [ContentDigest: URL]()
    var received = [ContentDigest: Int]()
    var sum = 0
    var failure: CatalogError?
    for await event in downloader.download(files) {
      switch event {
      case .progress(let digest, let bytes, _):
        sum += bytes - received[digest, default: 0]
        received[digest] = bytes
        setActivity(.downloading(received: sum, total: total), of: novel)
        progress(.downloading(novel, received: sum, total: total))
      case .completed(let digest, let url):
        kept[digest] = url
      case .failed(_, let error):
        if case .outOfSpace = error { failure = error } else if failure == nil { failure = error }
      }
    }
    if Task.isCancelled { throw .cancelled }
    if let failure { throw UpdateError(failure) }
    return kept
  }

  private func preflight(_ needed: Int, at folder: URL) throws(UpdateError) {
    guard let space, needed > 0 else { return }
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    } catch {
      throw .folderUnavailable
    }
    guard let available = space.availableBytes(at: folder), available < needed else { return }
    throw .outOfSpace(needed: needed, available: available)
  }

  /// A stored cover goes into the package from its blob; one this device cannot read back intact is fetched from the catalog instead, never dropped.
  private func readableCovers(_ blueprint: inout UpdateBlueprint) async -> [ContentDigest: URL] {
    var covers = [ContentDigest: URL]()
    for (index, image) in blueprint.images.enumerated() {
      guard case .local(let record, _) = image.source else { continue }
      if let blob = record.blob, let url = try? await stores.blobs(.content).localURL(of: blob), ContentDigest.of(fileAt: url) == record.sha256,
        (try? UpdatePackage.sniff(url)) != nil
      {
        covers[record.sha256] = url
      } else {
        blueprint.fetchCover(at: index)
      }
    }
    return covers
  }

  /// The import creates or settles the work; a novel downloaded before the library knew its source is linked to it only once that succeeded.
  private func link(_ novel: NovelID, to source: UUID, path: String?) async throws(UpdateError) {
    try await writeMain { transaction in
      let key = ReaderKey.work(novel)
      switch try WorkRecord.read(key: key, in: transaction) {
      case .absent:
        return
      case .readable(let entry):
        guard entry.record.source == nil else { return }
        try WorkRecord.edit(key: key, in: &transaction) { $0.source = WorkSource(source: source, path: path) }
      case .unreadable(let reason):
        throw ReaderRecordError.unreadable(key.ref, reason)
      }
    }
  }

  /// Drops the ledger rows and downloads of novels no longer followed, leaving any update under way alone.
  private func sweep(keeping library: FollowedLibrary) async throws(UpdateError) {
    try await ledger.prune(keeping: Set(library.works.map(\.key)), running: running)
    let kept = Set(library.works.map { Self.folderName(of: $0.novel) } + running.map(Self.folderName))
    for source in subfolders(of: directory) {
      for novel in subfolders(of: source) where !kept.contains(novel.lastPathComponent) { try? FileManager.default.removeItem(at: novel) }
    }
  }

  func followedLibrary() async throws(UpdateError) -> FollowedLibrary {
    let (works, sources): ([WorkRecord], [SourceRecord])
    let books: [NovelID: String?]
    do {
      (works, sources) = try await stores.main.read { transaction in
        let works = try WorkRecord.listing(in: transaction).entries.filter { !$0.isRemoved && $0.record.followed && $0.record.source != nil }.map(\.record)
        let sources = try SourceRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record)
        return (works, sources)
      }
      books = try await stores.content.read { transaction in
        Dictionary(
          try BookRecord.listing(in: transaction).entries.compactMap { entry in
            entry.isRemoved ? nil : entry.record.storedRevision.map { (entry.record.novel, $0) }
          }
        ) { first, _ in first }
      }
    } catch {
      throw UpdateError(storing: error)
    }
    let followed = works.compactMap { work -> FollowedWork? in
      guard let source = work.source?.source else { return nil }
      return FollowedWork(record: work, source: source, stored: books[work.novel])
    }
    return FollowedLibrary(works: followed, sources: Dictionary(sources.map { ($0.id, $0) }) { first, _ in first })
  }

  /// Observers hear of a new phase at once and of progress within a phase at most every ``activityInterval``.
  func setActivity(_ value: UpdateActivity?, of novel: NovelID) {
    let previous = activity[novel]
    guard previous != value else { return }
    activity[novel] = value
    let now = ContinuousClock.now
    if previous?.phase == value?.phase, let last = signalled[novel], now - last < Self.activityInterval { return }
    signalled[novel] = value == nil ? nil : now
    activitySignals += 1
    for observer in observers.values { observer.yield() }
  }

  var observerCount: Int { observers.count }

  func activityChanges() -> AsyncStream<Void> {
    let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    observers[id] = continuation
    continuation.onTermination = { _ in Task { await self.stopObserving(id) } }
    return stream
  }

  private func stopObserving(_ id: UUID) {
    observers[id] = nil
  }

  /// Whether this catalog has named the stored revision, so that replacing it moves the novel forward.
  private static func names(_ stored: String?, manifest: NovelManifest, row: WorkLedgerRow) -> Bool {
    stored == nil || stored == manifest.revision || row.knows(stored)
  }

  /// A stored revision the catalog never named is replaced only by a change the feed lists after a check first saw that revision stored here.
  private static func replaces(_ stored: String?, with manifest: NovelManifest, row: WorkLedgerRow, named: [String], newest: UpdatesFeed.Change?) -> Bool {
    if names(stored, manifest: manifest, row: row) || named.contains(stored ?? "") { return true }
    guard let newest, newest.revision == manifest.revision, let sighting = row.sighting, sighting.revision == stored, let through = sighting.through else {
      return false
    }
    return newest.atMillis > through
  }

  private static func named(in feed: UpdatesFeed?, for novels: Set<NovelID>) -> [NovelID: [String]] {
    var named = [NovelID: [String]]()
    for change in (feed?.changes ?? []).sorted(by: { $0.atMillis < $1.atMillis }) where novels.contains(change.id) {
      named[change.id, default: []].append(change.revision)
    }
    return named
  }

  private func work(_ novel: NovelID, includingRemoved: Bool = false) async throws(UpdateError) -> ReaderEntry<WorkRecord>? {
    let entry: ReaderEntry<WorkRecord>?
    do {
      entry = try await stores.main.read { transaction in
        let key = ReaderKey.work(novel)
        switch try WorkRecord.read(key: key, in: transaction) {
        case .absent: return nil
        case .readable(let entry): return entry
        case .unreadable(let reason): throw ReaderRecordError.unreadable(key.ref, reason)
        }
      }
    } catch {
      throw UpdateError(storing: error)
    }
    guard let entry, includingRemoved || !entry.isRemoved else { return nil }
    return entry
  }

  private func work(_ novel: NovelID) async throws(UpdateError) -> WorkRecord? {
    try await work(novel, includingRemoved: false)?.record
  }

  private func liveSource(_ id: UUID) async throws(UpdateError) -> SourceRecord {
    let source: SourceRecord?
    do {
      source = try await stores.main.read { transaction in try SourceRecord.read(id: id, in: transaction).entry.flatMap { $0.isRemoved ? nil : $0.record } }
    } catch {
      throw UpdateError(storing: error)
    }
    guard let source else { throw .sourceNotFound(id) }
    return source
  }

  private func client(for source: SourceRecord) throws(UpdateError) -> CatalogClient {
    do {
      let origin = try CatalogOrigin(source.url)
      let requester = CatalogRequester(source: source.id, origin: origin, credentials: credentials, clock: clock, pacer: pacer)
      return CatalogClient(requester: requester, transport: transport)
    } catch {
      throw UpdateError(error)
    }
  }

  private func manifestPath(_ novel: NovelID, entry: ShardEntry?, work: WorkRecord?) throws(UpdateError) -> CatalogPath {
    if let path = entry?.novel { return path }
    guard let text = work?.source?.path, let path = CatalogPath(text) else { throw .notInCatalog(novel) }
    return path
  }

  func mirrored<T: Sendable>(_ body: () async throws(CatalogError) -> T) async throws(UpdateError) -> T {
    do {
      return try await body()
    } catch {
      throw UpdateError(error)
    }
  }

  private func writeMain(_ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async throws(UpdateError) {
    do {
      try await stores.main.write(body)
    } catch {
      throw UpdateError(storing: error)
    }
  }

  private func folder(of source: UUID) -> URL {
    directory.appending(path: source.uuidString.lowercased(), directoryHint: .isDirectory)
  }

  private func subfolders(of folder: URL) -> [URL] {
    (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
  }

  private static func folderName(of novel: NovelID) -> String {
    String(ReadingHash.sha256Hex(Data(novel.text.utf8)).prefix(32))
  }
}
