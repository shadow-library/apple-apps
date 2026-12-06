import Foundation
import ReaderCore
import ShadowAppShell
import ShadowStore
import Testing

@testable import Reader

@Suite("CatalogContentFetcher", TestTimeLimit.standard)
@MainActor
struct CatalogContentFetcherTests {
  private static let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair", cover: Data("cover-bytes".utf8))

  @Test("should offer the catalog a novel came from, and nothing for one from a file")
  func shouldOfferTheLinkedCatalog() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    let engine = harness.engine()
    let fetcher = CatalogContentFetcher(service: harness.service(updates: engine), updates: engine)
    let novel = try LibraryHarness.novel(Self.stair.id)
    #expect(await fetcher.offers(for: novel).isEmpty)

    try await engine.follow(try harness.site.entry(Self.stair), from: source)
    let offers = await fetcher.offers(for: novel)
    #expect(offers.map(\.id) == [source.uuidString.lowercased()])
    #expect(offers.map(\.name) == ["Test Catalog"])
    #expect(offers.map(\.detail) == ["catalog.example.org"])

    await #expect(throws: BrowseError.unknownOffer) { try await fetcher.fetch(ContentOffer(id: "not-a-source", name: "", detail: nil), for: novel) }
  }

  @Test("should add the novel and keep it unfollowed when the owner did not follow it, even when the download fails")
  func shouldKeepTheFollowChoice() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    let novel = try LibraryHarness.novel(Self.stair.id)
    let updates = ScriptedUpdates(engine: harness.engine(), scripts: [novel: .fail(.outOfSpace(needed: 10, available: 0))])
    let fetcher = CatalogContentFetcher(service: harness.service(updates: updates), updates: updates)

    #expect(try await fetcher.add(try harness.site.entry(Self.stair), from: source))
    await #expect(throws: UpdateError.self) { try await fetcher.download(novel, from: source) { _ in } }

    let work = try #require(try await harness.library.reads.detail(of: novel))
    #expect(!work.followed)
    #expect(work.item.work.source?.source == source)
    #expect(updates.planned == [novel])
    #expect(updates.applied == [novel])
    #expect(try await !fetcher.add(try harness.site.entry(Self.stair), from: source))
  }

  @Test("should keep following a novel already followed, whatever a screen last read")
  func shouldKeepFollowing() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    let novel = try LibraryHarness.novel(Self.stair.id)
    let engine = harness.engine()
    let fetcher = CatalogContentFetcher(service: harness.service(updates: engine), updates: engine)
    try await engine.follow(try harness.site.entry(Self.stair), from: source)

    #expect(try await !fetcher.add(try harness.site.entry(Self.stair), from: source))
    #expect(try await harness.library.reads.detail(of: novel)?.followed == true)
  }

  @Test("should download the novel and hand its import to search indexing")
  func shouldDownloadAndIndex() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair")
    try harness.site.publish([stair])
    let source = try await harness.addSource()
    try await harness.importDirectly(stair)
    try harness.site.publish([CatalogHarness.trimmed(stair)])
    let novel = try LibraryHarness.novel(stair.id)
    let updates = ScriptedUpdates(engine: harness.engine(), scripts: [novel: .forward])
    let indexing = RecordingIndexing()
    let fetcher = CatalogContentFetcher(service: harness.service(updates: updates), updates: updates, sideEffects: indexing)

    #expect(try await !fetcher.add(try harness.site.entry(CatalogHarness.trimmed(stair)), from: source))
    let outcome = try await fetcher.download(novel, from: source) { _ in }

    #expect(outcome.imported != nil)
    #expect(outcome.revision == "rev-2")
    #expect(indexing.calls == [RecordingIndexing.Call(novel: novel, imported: true, wasCancelled: false)])
    #expect(try await ContentReads(stores: harness.stores).listing(of: novel).chapters.filter(\.isInSource).map(\.record.chapter.text) == ["c1"])
    #expect(try await harness.library.reads.detail(of: novel)?.followed == false)
  }

  @Test("should serve a catalog cover only as the bytes its manifest's SHA-256 names")
  func shouldServeVerifiedCovers() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair, SiteNovel(id: "plain", title: "Plain")])
    let source = try await harness.addSource()
    _ = try await harness.service().refresh(try await harness.summary(source))
    let covers = CatalogCoverSource(service: harness.service(), directory: harness.base.root.appending(path: "covers", directoryHint: .isDirectory))
    let novel = try LibraryHarness.novel(Self.stair.id)

    let artwork = try #require(await covers.artwork(for: novel))
    #expect(artwork.digest == CatalogFixture.hex(Data("cover-bytes".utf8)))
    #expect(await covers.data(of: artwork) == Data("cover-bytes".utf8))
    #expect(await covers.artwork(for: try LibraryHarness.novel("plain")) == nil)
    #expect(await covers.data(of: CoverArtwork(novel: novel, digest: String(repeating: "0", count: 64))) == nil)

    _ = await covers.artwork(for: novel)
    #expect(harness.site.requests(to: Self.stair.manifestPath) == 1)
  }

  @Test("should never ask a catalog for the cover of a novel imported from a file")
  func shouldLeaveImportedCoversAlone() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    _ = try await harness.service().refresh(try await harness.summary(source))
    try await harness.importDirectly(Self.stair)
    let covers = CatalogCoverSource(service: harness.service(), directory: harness.base.root.appending(path: "covers", directoryHint: .isDirectory))

    #expect(await covers.artwork(for: try LibraryHarness.novel(Self.stair.id)) == nil)
    #expect(harness.site.requests(to: Self.stair.manifestPath) == 0)
  }
}

@Suite("CatalogNovelModel", TestTimeLimit.standard)
@MainActor
struct CatalogNovelModelTests {
  @Test("should read the catalog's entry offline and size its download from the manifest without planning anything")
  func shouldMeasureTheDownload() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let novel = SiteNovel(id: "glass-stair", title: "The Glass Stair", cover: Data("cover-bytes".utf8))
    try harness.site.publish([novel])
    let source = try await harness.addSource()
    let engine = harness.engine()
    let service = harness.service(updates: engine)
    _ = try await service.refresh(try await harness.summary(source))
    let model = CatalogNovelModel(source: source, novel: try LibraryHarness.novel(novel.id), context: harness.browseContext(updates: engine))

    await model.load()
    #expect(model.entry.value??.title == "The Glass Stair")
    #expect(model.summary?.name == "Test Catalog")
    await model.measureDownload()
    let expected = novel.chapters.reduce(0) { $0 + Data($1.text.utf8).count } + Data("cover-bytes".utf8).count
    #expect(model.downloadBytes == expected)
    #expect(!model.isInLibrary)
    #expect(try await engine.list().items.isEmpty)
  }

  @Test("should say a novel the catalog no longer lists is missing rather than failing")
  func shouldShowAMissingNovel() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    let source = try await harness.addSource()
    let model = CatalogNovelModel(source: source, novel: try LibraryHarness.novel("gone"), context: harness.browseContext())
    await model.load()
    #expect(model.entry == .loaded(nil))
  }

  private static let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair")

  /// The novel is on this device at its first revision and the catalog has trimmed it, so a download is a real apply that needs no file.
  private func loaded(_ harness: CatalogHarness, updates: ScriptedUpdates, indexing: RecordingIndexing = RecordingIndexing()) async throws -> CatalogNovelModel {
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    try await harness.importDirectly(Self.stair)
    try harness.site.publish([CatalogHarness.trimmed(Self.stair)])
    _ = try await harness.service().refresh(try await harness.summary(source))
    let model = CatalogNovelModel(
      source: source, novel: try LibraryHarness.novel(Self.stair.id), context: harness.browseContext(updates: updates, sideEffects: indexing))
    await model.load()
    return model
  }

  @Test("should download a novel, index it, then open its first chapter; Read Chapter 1 opens one on this device at once")
  func shouldReadTheFirstChapter() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let novel = try LibraryHarness.novel(Self.stair.id)
    let updates = ScriptedUpdates(engine: harness.engine(), scripts: [novel: .forward])
    let indexing = RecordingIndexing()
    let model = try await loaded(harness, updates: updates, indexing: indexing)
    let observer = Task { await model.observe() }
    defer { observer.cancel() }
    var opened = [(NovelID, ReadingAnchor?)]()
    let first = try CatalogFixture.chapter("c1")

    model.startDownload { opened.append(($0, $1)) }
    await model.settle()

    #expect(opened.map(\.0) == [novel])
    #expect(opened.first?.1?.chapter == first)
    #expect(indexing.calls.map(\.imported) == [true])
    #expect(model.downloadFailure == nil)
    #expect(!model.addedButNotDownloaded)
    #expect(model.activity == nil)
    #expect(!model.isFollowed)

    let onDevice = CatalogNovelModel(
      source: model.source, novel: novel, context: harness.browseContext(updates: updates, library: harness.base.library(onDevice: [novel])))
    let deviceObserver = Task { await onDevice.observe() }
    defer { deviceObserver.cancel() }
    await onDevice.load()
    try await LibraryHarness.eventually { onDevice.isOnDevice }
    await onDevice.readFirstChapter { opened.append(($0, $1)) }
    #expect(opened.count == 2)
    #expect(opened.last?.1?.chapter == first)
    #expect(updates.applied == [novel])
  }

  @Test("should start the download for Read Chapter 1 when the novel isn't on this device")
  func shouldDownloadToReadTheFirstChapter() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    _ = try await harness.service().refresh(try await harness.summary(source))
    let novel = try LibraryHarness.novel(Self.stair.id)
    let updates = ScriptedUpdates(engine: harness.engine(), scripts: [novel: .fail(.downloadMissing)])
    let model = CatalogNovelModel(source: source, novel: novel, context: harness.browseContext(updates: updates))
    await model.load()
    var opened = [NovelID]()

    await model.readFirstChapter { novel, _ in opened.append(novel) }
    await model.settle()

    #expect(updates.applied == [novel])
    #expect(opened.isEmpty)
    #expect(model.addedButNotDownloaded)
    #expect(model.downloadFailure?.detail == "reader_update.download_missing")
  }

  @Test("should not say a novel already in the library was added when only its download failed")
  func shouldNotClaimAnAdd() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let novel = try LibraryHarness.novel(Self.stair.id)
    let updates = ScriptedUpdates(engine: harness.engine(), scripts: [novel: .fail(.downloadMissing)])
    let model = try await loaded(harness, updates: updates)

    model.startDownload()
    await model.settle()
    #expect(model.downloadFailure?.detail == "reader_update.download_missing")
    #expect(!model.addedButNotDownloaded)
  }

  @Test("should forget the update ledger's rows when unfollowing")
  func shouldForgetOnUnfollow() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let novel = try LibraryHarness.novel(Self.stair.id)
    let updates = ScriptedUpdates(engine: harness.engine())
    let model = try await loaded(harness, updates: updates)
    let observer = Task { await model.observe() }
    defer { observer.cancel() }

    await model.toggleFollow()
    try await LibraryHarness.eventually { model.isFollowed }
    await model.toggleFollow()
    try await LibraryHarness.eventually { !model.isFollowed }
    #expect(updates.forgotten == [novel])
  }

  @Test("should offer a report only through the catalog's own contact")
  func shouldOfferAReport() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let model = try await loaded(harness, updates: ScriptedUpdates(engine: harness.engine()))
    guard case .email(let address, let url) = try #require(model.reportLink) else {
      Issue.record("expected an email report, found \(String(describing: model.reportLink))")
      return
    }
    #expect(address == "editor@example.org")
    #expect(url.scheme == "mailto")
    #expect(url.absoluteString.hasPrefix("mailto:editor@example.org?"))
  }
}

@Suite("SourcesModel", TestTimeLimit.standard)
@MainActor
struct SourcesModelTests {
  @Test("should remove a catalog's record, mirror, update ledger and token together")
  func shouldRemoveEverything() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([SiteNovel(id: "glass-stair", title: "The Glass Stair")])
    let source = try await harness.addSource()
    let engine = harness.engine()
    let model = SourcesModel(service: harness.service(updates: engine))
    let observer = Task { await model.observe() }
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.list.count == 1 }
    #expect(model.saveToken(.valid("abc123"), for: source))
    let summary = try #require(model.source(source))
    await model.refresh(summary)
    await model.loadFacts(source)
    #expect(model.facts[source] == SourceFacts(count: 1, contact: "editor@example.org"))
    #expect(model.tokens[source] == .saved)
    #expect(harness.site.authorizations.allSatisfy { $0 == "Bearer abc123" })

    #expect(await model.remove(summary))
    try await LibraryHarness.eventually { model.list.isEmpty }
    #expect(harness.tokens.stored.isEmpty)
    #expect(try await harness.mirror.state(of: source).index == nil)
    #expect(model.facts[source] == nil)
  }

  @Test("should show a refresh failure on its catalog only")
  func shouldKeepRefreshFailuresPerSource() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    harness.site.fail("index.json")
    let source = try await harness.addSource()
    let model = SourcesModel(service: harness.service())
    let observer = Task { await model.observe() }
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.list.count == 1 }
    await model.refresh(try #require(model.source(source)))
    #expect(model.refreshFailures[source]?.detail == "catalog.unavailable")
    #expect(model.source(source)?.indexedAt == nil)
  }

  @Test("should not save a token that cannot be sent")
  func shouldRefuseBadTokens() throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let model = SourcesModel(service: harness.service())
    #expect(!model.saveToken(.invalid, for: UUID()))
    #expect(!model.saveToken(.none, for: UUID()))
    #expect(harness.tokens.stored.isEmpty)
  }
}
