import Foundation
import Observation
import ReaderCore
import ShadowAppShell
import Synchronization
import Testing

@testable import Reader

@Suite("UpdatesModel", TestTimeLimit.standard)
@MainActor
struct UpdatesModelTests {
  private static let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair")
  private static let lantern = SiteNovel(id: "lantern-keeper", title: "Lantern Keeper")
  private static let orchard = SiteNovel(id: "night-orchard", title: "Night Orchard")

  private struct Fixture {
    let harness: CatalogHarness
    let updates: ScriptedUpdates
    let model: UpdatesModel
    let observer: Task<Void, Never>
    let source: UUID
  }

  private func fixture(
    _ novels: [SiteNovel], metered: Bool = false, indexing: any UpdateSideEffects = NoUpdateSideEffects(),
    revise: (SiteNovel) -> SiteNovel = CatalogHarness.revised
  ) async throws -> Fixture {
    let harness = try CatalogHarness()
    let source = try await harness.addSource()
    let engine = harness.engine()
    try await harness.availableUpdates(novels, source: source, engine: engine, revise: revise)
    let updates = ScriptedUpdates(engine: engine)
    let model = UpdatesModel(
      service: updates, library: harness.library, sideEffects: indexing, conditions: FixedConditions(conditions: DeviceConditions(isMetered: metered)))
    let observer = Task { await model.observe() }
    await model.check()
    try await LibraryHarness.eventually { model.availableCount == novels.count }
    return Fixture(harness: harness, updates: updates, model: model, observer: observer, source: source)
  }

  private func finish(_ fixture: Fixture) {
    fixture.observer.cancel()
    fixture.harness.tearDown()
  }

  private static func novel(_ site: SiteNovel) throws -> NovelID { try LibraryHarness.novel(site.id) }

  @Test("should group every followed novel by what it needs, with an update's counts")
  func shouldGroupTheList() async throws {
    let fixture = try await fixture([Self.stair, Self.lantern])
    defer { finish(fixture) }
    let model = fixture.model

    #expect(model.groups.map(\.section) == [.available])
    #expect(model.groups.first?.items.map(\.title) == ["Lantern Keeper", "The Glass Stair"])
    let item = try #require(model.item(try Self.novel(Self.stair)))
    #expect(UpdateRowAction(item.state) == .update)
    #expect(item.newChapters == 1)
    #expect(UpdateStateText.changes(of: try #require(item.update)).first == "1 new")
    #expect(model.lastChecked == CatalogHarness.now)
    #expect(model.canUpdateAll)
    #expect(model.pendingBytes > 0)
  }

  @Test("should run Update All one novel at a time, record each failure by its code and go on")
  func shouldUpdateAllInOrder() async throws {
    let fixture = try await fixture([Self.stair, Self.lantern, Self.orchard])
    defer { finish(fixture) }
    let (model, updates) = (fixture.model, fixture.updates)
    let stair = try Self.novel(Self.stair)
    let lantern = try Self.novel(Self.lantern)
    let orchard = try Self.novel(Self.orchard)
    updates.script(stair, .fail(.outOfSpace(needed: 2_048, available: 10)))
    updates.script(lantern, .fail(.catalog(.unavailable(status: 503, retryAfter: nil))))
    updates.script(orchard, .fail(.downloadMissing))

    model.updateAll()
    model.updateAll()
    #expect(model.isRunning)
    await model.settle()

    #expect(Set(updates.applied) == [stair, lantern, orchard])
    #expect(updates.applied.count == 3)
    #expect(updates.planned.isEmpty)
    #expect(model.failures[stair]?.detail == "reader_update.out_of_space")
    #expect(model.failures[lantern]?.detail == "catalog.unavailable")
    #expect(model.failures[orchard]?.detail == "reader_update.download_missing")
    #expect(!model.isRunning)
    #expect(model.activity.isEmpty)
    #expect(model.failure == nil)
  }

  @Test("should tell a screen that reads the running state when the updates end")
  func shouldPublishTheEnd() async throws {
    let fixture = try await fixture([Self.stair])
    defer { finish(fixture) }
    let model = fixture.model
    fixture.updates.script(try Self.novel(Self.stair), .fail(.downloadMissing))

    model.updateAll()
    let changed = ObservedChange { _ = model.isRunning }
    await model.settle()

    #expect(changed.happened)
  }

  @Test("should apply every update in Update All and hand each import to search indexing")
  func shouldUpdateAll() async throws {
    let indexing = RecordingIndexing()
    let fixture = try await fixture([Self.stair, Self.lantern], indexing: indexing, revise: CatalogHarness.trimmed)
    defer { finish(fixture) }
    let (model, updates) = (fixture.model, fixture.updates)
    let stair = try Self.novel(Self.stair)
    let lantern = try Self.novel(Self.lantern)
    updates.script(stair, .forward)
    updates.script(lantern, .forward)

    model.updateAll()
    await model.settle()

    #expect(Set(indexing.calls.map(\.novel)) == [stair, lantern])
    #expect(indexing.calls.allSatisfy { $0.imported && !$0.wasCancelled })
    #expect(model.failures.isEmpty)
    #expect(model.activity.isEmpty)
    #expect(!model.isRunning)
    try await LibraryHarness.eventually { model.availableCount == 0 }
  }

  @Test("should download a new chapter from the catalog, import it and index it")
  func shouldDownloadANewChapter() async throws {
    let indexing = RecordingIndexing()
    let fixture = try await fixture([Self.stair], indexing: indexing)
    defer { finish(fixture) }
    let (model, updates) = (fixture.model, fixture.updates)
    let stair = try Self.novel(Self.stair)
    updates.script(stair, .forward)

    model.updateAll()
    await model.settle()

    #expect(model.failures.isEmpty)
    #expect(indexing.calls == [RecordingIndexing.Call(novel: stair, imported: true, wasCancelled: false)])
    let reads = ContentReads(stores: fixture.harness.stores)
    #expect(try await reads.listing(of: stair).chapters.map(\.record.chapter.text) == ["c1", "c2", "c3"])
    #expect(try await reads.markdown(of: try CatalogFixture.chapter("c3"), in: stair).text == "The door opened.")
    try await LibraryHarness.eventually { model.availableCount == 0 }
  }

  @Test("should still index an update that finished just as Cancel was pressed")
  func shouldIndexAfterALateCancel() async throws {
    let indexing = RecordingIndexing()
    let fixture = try await fixture([Self.stair], indexing: indexing, revise: CatalogHarness.trimmed)
    defer { finish(fixture) }
    let (model, updates) = (fixture.model, fixture.updates)
    let stair = try Self.novel(Self.stair)
    updates.script(stair, .forwardThen { await MainActor.run { model.cancel() } })

    model.updateAll()
    await model.settle()

    #expect(indexing.calls == [RecordingIndexing.Call(novel: stair, imported: true, wasCancelled: false)])
    #expect(model.failures.isEmpty)
  }

  @Test("should run a job queued while a cancelled update winds down")
  func shouldKeepJobsQueuedAfterCancel() async throws {
    let fixture = try await fixture([Self.stair, Self.lantern])
    defer { finish(fixture) }
    let (model, updates) = (fixture.model, fixture.updates)
    let stair = try Self.novel(Self.stair)
    let lantern = try Self.novel(Self.lantern)
    updates.script(stair, .waitForCancel)
    updates.script(lantern, .fail(.downloadMissing))

    model.update(try #require(model.item(stair)))
    var starts = updates.starts.makeAsyncIterator()
    #expect(await starts.next() == stair)
    model.cancel()
    model.update(try #require(model.item(lantern)))
    await model.settle()

    #expect(updates.applied == [stair, lantern])
    #expect(model.failures[stair] == nil)
    #expect(model.failures[lantern]?.detail == "reader_update.download_missing")
    #expect(!model.isRunning)
  }

  @Test("should forget a novel's update rows when it is unfollowed")
  func shouldForgetOnUnfollow() async throws {
    let fixture = try await fixture([Self.stair])
    defer { finish(fixture) }
    let stair = try Self.novel(Self.stair)
    await fixture.model.unfollow(try #require(fixture.model.item(stair)))
    #expect(fixture.updates.forgotten == [stair])
    #expect(try await fixture.harness.library.reads.detail(of: stair)?.followed == false)
  }

  @Test("should read the list again on Try Again, and stop when its screen goes")
  func shouldRetryTheList() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let updates = ScriptedUpdates(engine: harness.engine())
    updates.failList(times: 1)
    let model = UpdatesModel(service: updates, library: harness.library)
    let observer = Task { await model.observe() }
    try await LibraryHarness.eventually { if case .failed = model.list.state { true } else { false } }

    model.retryList()
    try await LibraryHarness.eventually { model.list.state.value != nil }
    observer.cancel()
    await observer.value
    model.retryList()
  }

  @Test("should stop on Cancel without reporting the stopped update as a failure")
  func shouldCancelQuietly() async throws {
    let fixture = try await fixture([Self.stair, Self.lantern])
    defer { finish(fixture) }
    let (model, updates) = (fixture.model, fixture.updates)
    updates.script(try Self.novel(Self.stair), .waitForCancel)
    updates.script(try Self.novel(Self.lantern), .waitForCancel)

    model.updateAll()
    var starts = updates.starts.makeAsyncIterator()
    let first = try #require(await starts.next())
    try await LibraryHarness.eventually { model.activity[first] == .downloading(received: 5, total: 10) }
    #expect(model.isQueued(first))

    model.cancel()
    await model.settle()
    #expect(updates.applied == [first])
    #expect(model.failures.isEmpty)
    #expect(model.failure == nil)
    #expect(model.queue.isEmpty)
    #expect(!model.isRunning)
  }

  @Test("should plan again when a failed update is retried")
  func shouldRetryWithANewPlan() async throws {
    let fixture = try await fixture([Self.stair])
    defer { finish(fixture) }
    let (model, updates) = (fixture.model, fixture.updates)
    let stair = try Self.novel(Self.stair)
    updates.script(stair, .fail(.downloadMissing))
    model.update(try #require(model.item(stair)))
    await model.settle()
    #expect(model.failures[stair] != nil)

    updates.script(stair, .fail(.folderUnavailable))
    model.retry(stair)
    #expect(model.failures[stair] == nil)
    await model.settle()
    #expect(updates.planned == [stair])
    #expect(updates.applied == [stair, stair])
    #expect(model.failures[stair]?.detail == "reader_update.folder_unavailable")
  }

  @Test("should warn about a metered connection in the review of a first download")
  func shouldReviewOnAMeteredConnection() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let engine = harness.engine()
    try harness.site.publish([Self.stair])
    try await engine.follow(try harness.site.entry(Self.stair), from: source)
    let model = UpdatesModel(
      service: engine, library: harness.library, sideEffects: NoUpdateSideEffects(), conditions: FixedConditions(conditions: DeviceConditions(isMetered: true)))
    let observer = Task { await model.observe() }
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.list.state.value?.items.count == 1 }
    let item = try #require(model.list.state.value?.items.first)
    #expect(item.state == .notDownloaded)
    #expect(UpdateRowAction(item.state) == .download)
    #expect(model.groups.map(\.section) == [.notDownloaded])

    await model.prepareReview(of: item)
    let review = try #require(model.review)
    #expect(review.isMetered)
    #expect(review.update.isFirstDownload)
    #expect(review.update.newChapters.count == 2)
    #expect(review.bytes > 0)
    #expect(model.planning == nil)
  }

  @Test("should show a catalog that could not be checked, by its code, without failing the check")
  func shouldReportSourceFailures() async throws {
    let fixture = try await fixture([Self.stair])
    defer { finish(fixture) }
    fixture.harness.site.fail("updates.json")
    fixture.harness.site.fail("index.json")
    await fixture.model.check()
    try await LibraryHarness.eventually { !fixture.model.failingSources.isEmpty }
    #expect(fixture.model.failingSources.first?.failureCode == "catalog.unavailable")
    #expect(fixture.model.checkFailure == nil)
  }
}

@Suite("UpdatesSections", TestTimeLimit.quick)
struct UpdatesSectionsTests {
  @Test("should put each state in its section with its action")
  func shouldMapStates() {
    let cases: [(UpdateItemState, UpdatesSection, UpdateRowAction)] = [
      (.notDownloaded, .notDownloaded, .download),
      (.notChecked, .notChecked, .none),
      (.upToDate, .upToDate, .none),
      (.localRevision, .localRevision, .replace),
      (.notInCatalog, .notInCatalog, .unfollow),
      (.sourceRemoved, .sourceRemoved, .unfollow),
      (.updating(.preparing), .available, .none),
      (.updating(.downloading(received: 1, total: 2)), .available, .none),
    ]
    for (state, section, action) in cases {
      #expect(UpdatesSection(state) == section, "\(state)")
      #expect(UpdateRowAction(state) == action, "\(state)")
    }
  }

  @Test("should show a fraction only when the total is known")
  func shouldMeasureProgress() {
    #expect(UpdatesText.fraction(.downloading(received: 5, total: 10)) == 0.5)
    #expect(UpdatesText.fraction(.downloading(received: 5, total: 0)) == nil)
    #expect(UpdatesText.fraction(.preparing) == nil)
  }
}

/// Whether anything `read` looked at has changed since, as a view redrawing on it would learn.
final class ObservedChange: Sendable {
  private let flag = Mutex(false)

  @MainActor
  init(_ read: () -> Void) {
    withObservationTracking(read) { [self] in flag.withLock { $0 = true } }
  }

  var happened: Bool { flag.withLock { $0 } }
}
