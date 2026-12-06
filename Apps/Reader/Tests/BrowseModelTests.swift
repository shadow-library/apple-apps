import Foundation
import ReaderCore
import ShadowAppShell
import Testing

@testable import Reader

@Suite("BrowseModel", TestTimeLimit.standard)
@MainActor
struct BrowseModelTests {
  private static let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair", tags: ["mystery"], updatedAtMillis: 1_796_500_000_000)
  private static let lantern = SiteNovel(id: "lantern-keeper", title: "Lantern Keeper", tags: ["fantasy"], language: "fr", updatedAtMillis: 1_790_000_000_000)

  private func model(
    _ harness: CatalogHarness, conditions: DeviceConditions = DeviceConditions(), settings: ReaderSettingsRecord? = nil, now: Date = CatalogHarness.now
  ) -> BrowseModel {
    BrowseModel(context: harness.browseContext(conditions: conditions, settings: MemorySettings(settings), clock: { now }))
  }

  private func observing(_ model: BrowseModel) -> Task<Void, Never> {
    Task { await model.observe() }
  }

  @Test("should refresh a never-refreshed catalog on appearing, then browse its mirror")
  func shouldRefreshAndBrowse() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair, Self.lantern])
    let source = try await harness.addSource()
    let model = model(harness)
    let observer = observing(model)
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.allSources.count == 1 }
    #expect(model.neverRefreshed.map(\.id) == [source])

    await model.refreshIfNeeded()
    try await LibraryHarness.eventually { model.allSources.first?.indexedAt != nil }
    await model.loadHome()

    let home = try #require(model.home.value)
    #expect(home.all.map(\.entry.title) == ["Lantern Keeper", "The Glass Stair"])
    #expect(home.recent.first?.entry.title == "The Glass Stair")
    #expect(Set(home.tags.map(\.tag)) == ["mystery", "fantasy"])
    #expect(home.languages == ["en", "fr"])
    #expect(model.novelCount == 2)
    #expect(model.refreshFailures.isEmpty)

    await model.refreshIfNeeded()
    #expect(harness.site.requests(to: "index.json") == 1)
  }

  @Test("should leave the automatic refresh to a pull on a metered connection with Wi-Fi only on, or in Low Power Mode")
  func shouldHoldTheAutomaticRefresh() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    _ = try await harness.addSource()
    var wifiOnly = ReaderSettingsRecord()
    wifiOnly.checksOnWiFiOnly = true
    for (conditions, settings) in [(DeviceConditions(isMetered: true), wifiOnly), (DeviceConditions(isLowPower: true), ReaderSettingsRecord())] {
      let model = model(harness, conditions: conditions, settings: settings)
      let observer = observing(model)
      try await LibraryHarness.eventually { model.allSources.count == 1 }
      await model.refreshIfNeeded()
      observer.cancel()
      #expect(harness.site.requests(to: "index.json") == 0)
    }

    let model = model(harness, conditions: DeviceConditions(isMetered: true), settings: wifiOnly)
    let observer = observing(model)
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.allSources.count == 1 }
    await model.refreshShown()
    #expect(harness.site.requests(to: "index.json") == 1)
  }

  @Test("should search the mirror with the filters as a query")
  func shouldFilter() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair, Self.lantern])
    let source = try await harness.addSource()
    _ = try await harness.service().refresh(try await harness.summary(source))
    let model = model(harness)
    let observer = observing(model)
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.allSources.count == 1 }

    model.filters.tag = "fantasy"
    #expect(model.isQuerying)
    await model.runQuery()
    #expect(model.results?.value?.map(\.entry.title) == ["Lantern Keeper"])

    model.clearFilters()
    model.filters.recency = .week
    #expect(model.query.updatedSinceMillis == BrowseRecency.week.sinceMillis(now: CatalogHarness.now))
    await model.runQuery()
    #expect(model.results?.value?.map(\.entry.title) == ["The Glass Stair"])

    model.clearFilters()
    model.search = "  glass "
    #expect(model.query.text == "glass")
    await model.runQuery()
    #expect(model.results?.value?.map(\.entry.title) == ["The Glass Stair"])

    model.search = "   "
    await model.runQuery()
    #expect(model.results == nil)
  }

  @Test("should leave the shown results alone when a newer keystroke cancels a search")
  func shouldIgnoreCancelledSearches() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    _ = try await harness.addSource()
    let model = model(harness)
    model.search = "glass"
    let first = Task { await model.runQuery() }
    first.cancel()
    await first.value
    #expect(model.results == nil)
  }

  @Test("should keep browsing the mirror offline and say so")
  func shouldBrowseOffline() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    let source = try await harness.addSource()
    _ = try await harness.service().refresh(try await harness.summary(source))
    harness.site.setOffline(true)
    let model = model(harness, now: Date(timeIntervalSince1970: 1_800_000_000 + 3 * 24 * 60 * 60))
    let observer = observing(model)
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.allSources.first?.indexedAt != nil }

    await model.refreshShown()
    #expect(!model.isOnline)
    #expect(model.refreshFailures[source]?.detail == "catalog.transport")
    #expect(model.isStale)
    await model.loadHome()
    #expect(model.home.value?.all.map(\.entry.title) == ["The Glass Stair"])

    harness.site.setOffline(false)
    await model.refreshShown()
    #expect(model.isOnline)
    #expect(model.refreshFailures.isEmpty)
  }

  @Test("should not refresh on appearing while the device is offline")
  func shouldNotRefreshOffline() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([Self.stair])
    _ = try await harness.addSource()
    let model = model(harness, conditions: DeviceConditions(isOnline: false))
    let observer = observing(model)
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.allSources.count == 1 }
    await model.refreshIfNeeded()
    #expect(harness.site.requests(to: "index.json") == 0)
    await model.loadHome()
    #expect(model.home.value?.isEmpty == true)
  }

  @Test("should stop narrowing to a catalog removed elsewhere")
  func shouldDropARemovedSelection() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let first = try await harness.addSource()
    let second = try await harness.addSource(named: "Second", at: "https://second.example.org/")
    let model = model(harness)
    let observer = observing(model)
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.allSources.count == 2 }
    model.selectedSource = second
    #expect(model.activeSource == second)
    #expect(model.shownSources.map(\.id) == [second])

    try await harness.library.writes.removeSource(second)
    try await LibraryHarness.eventually { model.allSources.count == 1 }
    #expect(model.activeSource == nil)
    #expect(model.shownSources.map(\.id) == [first])
  }

  @Test("should key a row by its catalog and novel, so one novel in two catalogs gets two rows")
  func shouldKeyRowsBySource() throws {
    let source = UUID()
    let other = UUID()
    #expect(BrowseAccessibilityID.rowKey(source: source, novel: "glass-stair") != BrowseAccessibilityID.rowKey(source: other, novel: "glass-stair"))
  }
}
