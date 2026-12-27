import Foundation
import Observation
import ReaderCore
import ShadowAppShell

struct BrowseContext {
  let catalog: CatalogService
  let library: ReaderLibrary
  let fetcher: CatalogContentFetcher
  let conditions: any DeviceConditionsProvider
  let settings: any ReaderSettingsStore
  var clock: @Sendable () -> Date = { Date() }

  var updates: any UpdateService { fetcher.updates }
}

struct BrowseHooks {
  var openNovel: ((NovelID) -> Void)?
  var openReader: ((NovelID, ReadingAnchor?) -> Void)?
  var openSource: ((UUID) -> Void)?
}

nonisolated struct BrowseQueryKey: Hashable, Sendable {
  let text: String
  let source: UUID?
  let filters: CatalogFilters
  let revision: Int
}

nonisolated struct BrowseHomeKey: Hashable, Sendable {
  let source: UUID?
  let sources: [UUID]
  let revision: Int
}

nonisolated struct BrowseHome: Equatable, Sendable {
  let recent: [CatalogSearchHit]
  let facets: CatalogFacets
  let count: Int

  static let empty = BrowseHome(recent: [], facets: .empty, count: 0)

  var isEmpty: Bool { count == 0 }
}

@Observable
final class BrowseModel {
  static let searchDelay = Duration.milliseconds(250)
  static let staleAfter: TimeInterval = 24 * 60 * 60
  static let recentLimit = 12
  static let labelLimit = 24

  let sources = ReadObserver<[CatalogSourceSummary]>()
  let library = ReadObserver<LibraryList>()
  var selectedSource: UUID?
  var search = ""
  var filters = CatalogFilters()
  var addingCatalog = false
  let results: CatalogPager
  let all: CatalogPager
  private(set) var home = Loadable<BrowseHome>.loading
  private(set) var refreshing: Set<UUID> = []
  private(set) var refreshFailures: [UUID: PresentedError] = [:]
  private(set) var refusedAccess: Set<UUID> = []
  private(set) var isOnline = true
  private(set) var mirrorRevision = 0
  @ObservationIgnored let context: BrowseContext
  @ObservationIgnored private var refreshedOnAppear: Set<UUID> = []

  init(context: BrowseContext) {
    self.context = context
    results = CatalogPager(catalogs: context.catalog)
    all = CatalogPager(catalogs: context.catalog)
  }

  var allSources: [CatalogSourceSummary] { sources.state.value ?? [] }

  /// A source removed on another device stops narrowing the view rather than leaving it empty.
  var activeSource: UUID? {
    guard let selectedSource, let list = sources.state.value else { return selectedSource }
    return list.contains { $0.id == selectedSource } ? selectedSource : nil
  }

  var shownSources: [CatalogSourceSummary] {
    guard let activeSource else { return allSources }
    return allSources.filter { $0.id == activeSource }
  }

  var neverRefreshed: [CatalogSourceSummary] { shownSources.filter { $0.indexedAt == nil } }

  var lastRefreshed: Date? {
    guard neverRefreshed.isEmpty else { return nil }
    return shownSources.compactMap(\.indexedAt).min()
  }

  var isStale: Bool {
    guard let lastRefreshed else { return false }
    return context.clock().timeIntervalSince(lastRefreshed) > Self.staleAfter
  }

  var isRefreshing: Bool { !refreshing.isEmpty }

  var isQuerying: Bool { !Self.trimmed(search).isEmpty || !filters.isEmpty }

  var query: CatalogQuery {
    filters.query(text: Self.trimmed(search), source: activeSource, now: context.clock())
  }

  var queryKey: BrowseQueryKey { BrowseQueryKey(text: Self.trimmed(search), source: activeSource, filters: filters, revision: mirrorRevision) }

  var homeKey: BrowseHomeKey { BrowseHomeKey(source: activeSource, sources: allSources.map(\.id), revision: mirrorRevision) }

  var novelCount: Int? {
    guard case .loaded(let home) = home else { return nil }
    return home.count
  }

  func isInLibrary(_ novel: NovelID) -> Bool {
    library.state.value?.items.contains { $0.work.novel == novel } == true
  }

  func source(_ id: UUID) -> CatalogSourceSummary? {
    allSources.first { $0.id == id }
  }

  func observe() async {
    isOnline = await context.conditions.current().isOnline
    let (catalog, reads) = (context.catalog, context.library.reads)
    async let sources: Void = sources.run { catalog.observeSources() }
    async let library: Void = library.run { reads.observeList(LibraryQuery()) }
    _ = await (sources, library)
  }

  func runQuery() async {
    guard isQuerying else {
      results.clear()
      return
    }
    if !Self.trimmed(search).isEmpty {
      do {
        try await Task.sleep(for: Self.searchDelay)
      } catch {
        return
      }
    }
    await results.load(query)
  }

  func loadHome() async {
    guard !allSources.isEmpty else {
      home = .loaded(.empty)
      return
    }
    let source = activeSource
    do {
      let recent = try await context.catalog.page(CatalogQuery(source: source, sort: .updated, limit: Self.recentLimit))
      let facets = try await context.catalog.facets(source: source)
      await all.load(CatalogQuery(source: source, sort: .title, limit: CatalogQuery.maximumLimit))
      guard !Task.isCancelled else { return }
      home = .loaded(BrowseHome(recent: recent.hits.filter { $0.entry.updatedAtMillis != nil }, facets: facets, count: recent.total))
    } catch {
      guard !Task.isCancelled, !CatalogErrors.isCancellation(error) else { return }
      home = .failed(CatalogErrors.presented(error))
    }
  }

  /// Pull to refresh and the Refresh button are the owner's choice; this one follows the update policy's rule for metered and low-power conditions.
  func refreshIfNeeded() async {
    guard isOnline else { return }
    let conditions = await context.conditions.current()
    guard UpdatePolicy(settings: try? await context.settings.current()).permitsAutomaticWork(conditions) else { return }
    let now = context.clock()
    var due = [CatalogSourceSummary]()
    for source in allSources where !refreshedOnAppear.contains(source.id) {
      if await needsRefresh(source, now: now) { due.append(source) }
    }
    guard !due.isEmpty else { return }
    refreshedOnAppear.formUnion(due.map(\.id))
    await refresh(due)
  }

  /// When a catalog was last read is synced, but its copy is not, so another device's refresh leaves nothing to browse here.
  private func needsRefresh(_ source: CatalogSourceSummary, now: Date) async -> Bool {
    guard let indexedAt = source.indexedAt, now.timeIntervalSince(indexedAt) <= Self.staleAfter else { return true }
    return (try? await context.catalog.index(of: source.id)) == nil
  }

  func refreshShown() async {
    await refresh(shownSources)
  }

  func refresh(_ sources: [CatalogSourceSummary]) async {
    let wanted = sources.filter { !refreshing.contains($0.id) }
    guard !wanted.isEmpty else { return }
    refreshing.formUnion(wanted.map(\.id))
    var reachedAny = false
    for source in wanted {
      do {
        _ = try await context.catalog.refresh(source)
        refreshFailures[source.id] = nil
        refusedAccess.remove(source.id)
        reachedAny = true
      } catch {
        if CatalogErrors.isCancellation(error) {
          refreshing.remove(source.id)
          continue
        }
        if let catalog = error as? CatalogError, CatalogErrors.isOffline(catalog) { isOnline = false }
        refreshFailures[source.id] = CatalogErrors.presented(error)
        if CatalogErrors.concernsAccess(error) { refusedAccess.insert(source.id) } else { refusedAccess.remove(source.id) }
      }
      refreshing.remove(source.id)
    }
    if reachedAny { isOnline = true }
    mirrorRevision += 1
  }

  func select(genre: NovelGenre) {
    filters.genres = [genre]
  }

  func select(tag: String) {
    filters.tags = [tag]
  }

  func clearFilters() {
    filters = CatalogFilters()
  }

  private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
