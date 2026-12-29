import CoreGraphics
import Foundation
import ReaderCore
import Security
import ShadowAppShell
import ShadowKeychain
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

  @Test("should read a library novel's genres from its linked catalog's list, and none before it is linked")
  func shouldReadTheLinkedCatalogsGenres() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let stair = Self.stair.with { $0.genres = [.fantasy, .mystery] }
    try harness.site.publish([stair])
    let source = try await harness.addSource()
    let engine = harness.engine()
    let service = harness.service(updates: engine)
    let fetcher = CatalogContentFetcher(service: service, updates: engine)
    let novel = try LibraryHarness.novel(stair.id)
    _ = try await service.refresh(try await harness.summary(source))
    #expect(await fetcher.genres(of: novel).isEmpty)

    try await engine.follow(try harness.site.entry(stair), from: source)
    #expect(await fetcher.genres(of: novel) == [.fantasy, .mystery])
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

  @Test("should show the catalog's new cover once its listing changes, and the last one known while offline")
  func shouldFollowAChangedCover() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    let service = harness.service()
    _ = try await service.refresh(try await harness.summary(source))
    let covers = CatalogCoverSource(service: service, directory: harness.base.root.appending(path: "covers", directoryHint: .isDirectory))
    let novel = try LibraryHarness.novel(Self.stair.id)
    let old = try #require(await covers.artwork(for: novel))
    let changed = Data("new-cover-bytes".utf8)

    try harness.site.publish([Self.stair.with { $0.revision = "rev-2" }.with { $0.cover = changed }])
    _ = try await service.refresh(try await harness.summary(source))
    harness.site.setOffline(true)
    #expect(await covers.artwork(for: novel) == old)
    harness.site.setOffline(false)

    let new = try #require(await covers.artwork(for: novel))
    #expect(new.digest == CatalogFixture.hex(changed))
    #expect(await covers.data(of: new) == changed)
  }

  @Test("should keep a downloaded novel's new cover after the update and a relaunch")
  func shouldKeepAnUpdatedCover() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let old = try #require(CoversTests.image(width: 300, height: 400).flatMap(CoverEncoding.jpeg.encode))
    let new = try #require(CoversTests.image(width: 200, height: 600).flatMap(CoverEncoding.jpeg.encode))
    let first = Self.stair.with { $0.cover = old }
    let second = first.with { $0.revision = "rev-2" }.with { $0.cover = new }
    let novel = try LibraryHarness.novel(first.id)
    let pixels = CoverPixels(points: 48, scale: 2)
    let disk = CoverDiskCache(directory: harness.base.root.appending(path: "disk-covers", directoryHint: .isDirectory))
    let launch = {
      CoverRepository(
        supplied: ContentCoverImages(reads: harness.base.content),
        catalog: CatalogCoverSource(service: harness.service(), directory: harness.base.root.appending(path: "covers", directoryHint: .isDirectory)), disk: disk)
    }
    let shape = { (covers: CoverRepository) async throws -> Double in
      let item = try #require(try await harness.base.library(onDevice: [novel]).reads.detail(of: novel)?.item)
      let image = try #require(await covers.load(CoverRequest(item: item), pixels: pixels, scale: 2)).image
      return Double(image.height) / Double(image.width)
    }
    try harness.site.publish([first])
    let source = try await harness.addSource()
    let engine = harness.engine()
    try await engine.follow(try harness.site.entry(first), from: source)
    try await engine.apply(try await engine.update(for: novel))
    let running = launch()
    #expect(try await shape(running) < 1.5)

    try harness.site.publish([second])
    let update = try #require(try await engine.check().available.first)
    #expect(try await shape(running) < 1.5)
    let following = Task { await running.follow(harness.stores.content) }
    defer { following.cancel() }
    let listed = CoverRequest(novel: novel, title: second.title, author: second.author, firstTag: second.tags.first, revision: second.revision)
    _ = await running.load(listed, pixels: pixels, scale: 2)
    let before = running.revision(of: novel)
    try await engine.apply(update)

    try? await LibraryHarness.eventually { running.revision(of: novel) != before }
    #expect(try await shape(running) > 2.5)
    #expect(try await shape(launch()) > 2.5)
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

  @Test("should offer a novel nobody follows the catalog's newer version and bring its new cover, even from an old listing")
  func shouldUpdateWithoutFollowing() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let first = Self.stair.with { $0.cover = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1]) }
    let second = first.with { $0.revision = "rev-2" }.with { $0.cover = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 2]) }
    let third = second.with { $0.revision = "rev-3" }.with { $0.cover = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 3]) }
    let novel = try LibraryHarness.novel(first.id)
    try harness.site.publish([first])
    let source = try await harness.addSource()
    let engine = harness.engine()
    let service = harness.service(updates: engine)
    _ = try await service.refresh(try await harness.summary(source))
    let context = harness.browseContext(updates: engine, library: harness.base.library(onDevice: [novel]))
    let model = CatalogNovelModel(source: source, novel: novel, context: context)
    let observer = Task { await model.observe() }
    defer { observer.cancel() }
    await model.load()
    model.startDownload()
    await model.settle()
    try await LibraryHarness.eventually { model.isOnDevice }
    #expect(!model.isFollowed)
    #expect(!model.hasNewerRevision)

    try harness.site.publish([second])
    _ = try await service.refresh(try await harness.summary(source))
    #expect(try await engine.check().available.isEmpty)
    await model.load()
    #expect(model.hasNewerRevision)
    try harness.site.publish([third])

    model.startDownload()
    await model.settle()
    try await LibraryHarness.eventually { !model.hasNewerRevision }
    #expect(model.downloadFailure == nil)
    #expect(!model.isFollowed)
    let cover = try #require(try await CoverReads(stores: harness.stores).cover(of: novel))
    #expect(try await harness.base.content.data(of: cover) == third.cover)

    try harness.site.publish([third.with { $0.revision = "rev-4" }])
    await model.toggleFollow()
    let found = try await engine.list().available.map(\.revision)
    #expect(found == ["rev-4"])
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
    let changed = ObservedChange { _ = model.isDownloading }
    await model.settle()
    #expect(changed.happened)
    #expect(!model.isDownloading)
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
    let page = try await harness.summary(source)
    let engine = harness.engine()
    let model = SourcesModel(service: harness.service(updates: engine))
    let observer = Task { await model.observe() }
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.list.count == 1 }
    #expect(model.save(.bearer("abc123"), for: page))
    let summary = try #require(model.source(source))
    await model.refresh(summary)
    await model.loadFacts(page)
    #expect(model.facts[source] == SourceFacts(count: 1, contact: "editor@example.org"))
    #expect(model.credentials[source] == .token)
    #expect(harness.site.authorizations.allSatisfy { $0 == "Bearer abc123" })

    #expect(await model.remove(summary))
    try await LibraryHarness.eventually { model.list.isEmpty }
    #expect(harness.credentials.stored.isEmpty)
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

  @Test("should replace a token with keys and remove them, dropping the failure the old ones left")
  func shouldReplaceAndRemoveCredentials() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    harness.site.fail("index.json", status: 401)
    let source = try await harness.addSource()
    let page = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    await model.loadFacts(page)
    #expect(model.credentials[source] == .absent)
    #expect(model.save(.bearer("abc123"), for: page))
    await model.refresh(page)
    #expect(model.refreshFailures[source]?.detail == "catalog.unauthorized")

    let keys = try KeyFixture.s3()
    #expect(model.save(keys, for: page))
    #expect(model.credentials[source] == .keys(region: "eu-west-1"))
    #expect(model.refreshFailures[source] == nil)
    #expect(harness.credentials.stored == [source: keys])

    model.removeCredential(for: source)
    #expect(model.credentials[source] == .absent)
    #expect(harness.credentials.stored.isEmpty)
  }

  @Test("should tell a damaged item from a keychain it cannot reach, and let either be replaced or removed")
  func shouldRecoverFromAnUnreadableItem() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    let source = try await harness.addSource()
    let page = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    harness.credentials.readingFailure = .credentials(.unexpectedStatus(errSecMissingEntitlement))
    await model.loadFacts(page)
    #expect(model.credentials[source] == .unavailable)
    harness.credentials.readingFailure = .credentials(.decoding("damaged"))
    await model.loadFacts(page)
    #expect(model.credentials[source] == .damaged)
    #expect(model.save(.bearer("abc123"), for: page))
    #expect(model.credentials[source] == .token)
    model.removeCredential(for: source)
    #expect(harness.credentials.stored.isEmpty)
  }

  private static let otherAddress = "https://s3.example.com/novels/"

  private static func typed(_ kind: SourceAccessForm.Kind? = nil) -> SourceAccessForm {
    var form = SourceAccessForm()
    if let kind { form.choose(kind) }
    form.token = "typed-token"
    form.region = "garage"
    form.keys = KeyFixture.form().keys
    return form
  }

  @Test("should drop what was typed when removing changes what is saved, whichever fields that leaves on screen")
  func shouldDropWhatWasTypedOnRemoval() async throws {
    let saved: [(CredentialState, CatalogCredential, String, SourceAccessForm.Kind)] = [
      (.keys(region: "eu-west-1"), try KeyFixture.s3(), Self.otherAddress, .token),
      (.token, .bearer("saved"), "https://novels.s3.eu-west-1.amazonaws.com/", .keys),
    ]
    for (state, credential, address, next) in saved {
      let harness = try CatalogHarness()
      defer { harness.tearDown() }
      let source = try await harness.addSource(at: address)
      let page = try await harness.summary(source)
      let model = SourcesModel(service: harness.service())
      #expect(model.save(credential, for: page))
      #expect(model.credentials[source] == state)
      model.edit(Self.typed(), of: page)

      model.removeCredential(for: source)
      let form = model.accessForm(of: page)
      #expect(form == SourceAccessForm())
      #expect(form.kind(for: SourceAccess(url: try CatalogFixture.url(address), state: .absent)) == next)
    }
  }

  @Test("should drop what was typed, but keep the kind chosen, when a reload or Refresh finds another state")
  func shouldDropWhatWasTypedOnReload() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    let source = try await harness.addSource()
    let page = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    await model.loadFacts(page)
    var chosen = SourceAccessForm()
    chosen.choose(.keys)

    model.edit(Self.typed(.keys), of: page)
    await model.loadFacts(page)
    #expect(model.accessForm(of: page) == Self.typed(.keys))
    try harness.credentials.save(try KeyFixture.s3(), for: source, at: page.url)
    await model.loadFacts(page)
    #expect(model.accessForm(of: page) == chosen)

    model.edit(Self.typed(.keys), of: page)
    try harness.credentials.save(.bearer("elsewhere"), for: source, at: page.url)
    await model.refresh(page)
    #expect(model.credentials[source] == .token)
    #expect(model.accessForm(of: page) == chosen)
  }

  @Test("should keep what was typed when a save or removal fails, and drop it once a save goes through")
  func shouldKeepWhatWasTypedOnFailure() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource(at: Self.otherAddress)
    let page = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    #expect(model.save(try KeyFixture.s3(), for: page))
    model.edit(Self.typed(), of: page)

    harness.credentials.failsRemoving = true
    model.removeCredential(for: source)
    #expect(model.failure != nil)
    #expect(model.accessForm(of: page) == Self.typed())
    harness.credentials.failsSaving = true
    #expect(!model.save(try KeyFixture.s3(), for: page))
    #expect(model.accessForm(of: page) == Self.typed())

    harness.credentials.failsSaving = false
    #expect(model.save(try KeyFixture.s3(), for: page))
    #expect(model.accessForm(of: page) == SourceAccessForm())
  }

  @Test("should keep each catalog's typed access apart, and drop it when its page goes away or the catalog is removed")
  func shouldKeepAccessFormsApart() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let model = SourcesModel(service: harness.service())
    var sources: [CatalogSourceSummary] = []
    for address in [CatalogSite.base, Self.otherAddress, "https://third.example.org/"] { sources.append(try await harness.summary(try await harness.addSource(at: address))) }
    model.edit(Self.typed(), of: sources[0])
    model.edit(Self.typed(.keys), of: sources[1])
    #expect(model.accessForm(of: sources[0]) == Self.typed())
    #expect(model.accessForm(of: sources[1]) == Self.typed(.keys))
    #expect(model.accessForm(of: sources[2]) == SourceAccessForm())

    model.forgetAccessForm(of: sources[0].id)
    #expect(model.accessForm(of: sources[0]) == SourceAccessForm())
    #expect(model.accessForm(of: sources[1]) == Self.typed(.keys))

    model.edit(Self.typed(), of: sources[0])
    #expect(await model.remove(sources[1]))
    #expect(model.accessForm(of: sources[1]) == SourceAccessForm())
    #expect(model.accessForm(of: sources[0]) == Self.typed())
  }

  @Test("should keep what was saved when the keychain refuses a replacement")
  func shouldReportARefusedReplacement() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let page = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    #expect(model.save(.bearer("first"), for: page))
    harness.credentials.failsSaving = true
    #expect(!model.save(.bearer("second"), for: page))
    #expect(model.failure != nil)
    #expect(model.credentials[source] == .token)
    #expect(harness.credentials.stored == [source: .bearer("first")])
  }
}
