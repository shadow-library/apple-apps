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

nonisolated enum BrowseRecency: String, CaseIterable, Identifiable, Sendable {
  case week
  case month
  case year

  var id: Self { self }

  func sinceMillis(now: Date) -> Int64 {
    let days: Double =
      switch self {
      case .week: 7
      case .month: 30
      case .year: 365
      }
    return Int64((now.timeIntervalSince1970 - days * 24 * 60 * 60) * 1000)
  }
}

nonisolated struct BrowseFilters: Hashable, Sendable {
  var tag: String?
  var language: String?
  var recency: BrowseRecency?

  var isEmpty: Bool { tag == nil && language == nil && recency == nil }
}

nonisolated struct BrowseQueryKey: Hashable, Sendable {
  let text: String
  let source: UUID?
  let filters: BrowseFilters
  let revision: Int
}

nonisolated struct BrowseHomeKey: Hashable, Sendable {
  let source: UUID?
  let sources: [UUID]
  let revision: Int
}

nonisolated struct BrowseHome: Equatable, Sendable {
  let recent: [CatalogSearchHit]
  let tags: [CatalogTagCount]
  let all: [CatalogSearchHit]
  let count: Int

  static let empty = BrowseHome(recent: [], tags: [], all: [], count: 0)

  var isEmpty: Bool { recent.isEmpty && all.isEmpty }

  var languages: [String] {
    Array(Set(all.compactMap { $0.entry.language?.lowercased() })).sorted()
  }
}

@Observable
final class BrowseModel {
  static let searchDelay = Duration.milliseconds(250)
  static let staleAfter: TimeInterval = 24 * 60 * 60
  static let recentLimit = 12
  static let tagLimit = 24
  static let allLimit = CatalogQuery.maximumLimit

  let sources = ReadObserver<[CatalogSourceSummary]>()
  let library = ReadObserver<LibraryList>()
  var selectedSource: UUID?
  var search = ""
  var filters = BrowseFilters()
  var addingCatalog = false
  private(set) var results: Loadable<[CatalogSearchHit]>?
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
    CatalogQuery(
      text: Self.trimmed(search), source: activeSource, tag: filters.tag, language: filters.language,
      updatedSinceMillis: filters.recency?.sinceMillis(now: context.clock()), limit: CatalogQuery.maximumLimit)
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
      results = nil
      return
    }
    if !Self.trimmed(search).isEmpty {
      do {
        try await Task.sleep(for: Self.searchDelay)
      } catch {
        return
      }
    }
    if results == nil { results = .loading }
    let query = query
    do {
      let hits = try await context.catalog.search(query)
      guard !Task.isCancelled else { return }
      results = .loaded(hits)
    } catch {
      guard !Task.isCancelled, !CatalogErrors.isCancellation(error) else { return }
      results = .failed(CatalogErrors.presented(error))
    }
  }

  func loadHome() async {
    guard !allSources.isEmpty else {
      home = .loaded(.empty)
      return
    }
    let source = activeSource
    do {
      let recent = try await context.catalog.browse(.recentlyUpdated, source: source, limit: Self.recentLimit)
      let tags = try await context.catalog.tags(source: source, limit: Self.tagLimit)
      let all = try await context.catalog.browse(.recentlyUpdated, source: source, limit: Self.allLimit).sorted {
        ($0.entry.title.localizedLowercase, $0.entry.id) < ($1.entry.title.localizedLowercase, $1.entry.id)
      }
      var count = 0
      for summary in shownSources { count += try await context.catalog.index(of: summary.id)?.count ?? 0 }
      guard !Task.isCancelled else { return }
      home = .loaded(BrowseHome(recent: recent.filter { $0.entry.updatedAtMillis != nil }, tags: tags, all: all, count: max(count, all.count)))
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
    let due = allSources.filter { source in
      guard !refreshedOnAppear.contains(source.id) else { return false }
      guard let indexedAt = source.indexedAt else { return true }
      return now.timeIntervalSince(indexedAt) > Self.staleAfter
    }
    guard !due.isEmpty else { return }
    refreshedOnAppear.formUnion(due.map(\.id))
    await refresh(due)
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

  func select(tag: String?) {
    filters.tag = tag
  }

  func clearFilters() {
    filters = BrowseFilters()
  }

  private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
