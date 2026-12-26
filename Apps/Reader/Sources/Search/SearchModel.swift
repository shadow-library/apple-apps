import Foundation
import Observation
import ReaderCore
import ShadowAppShell

nonisolated protocol LibrarySearching: Sendable {
  func search(_ text: String, scope: SearchScope, limit: Int) async throws(SearchIndexError) -> SearchResults
}

extension LibrarySearch: LibrarySearching {}

nonisolated protocol SearchIndexing: Sendable {
  func status() async throws(SearchIndexError) -> IndexStatus
  func rebuild(progress: @escaping @Sendable (IndexStatus) -> Void) async throws(SearchIndexError) -> IndexingReport
}

nonisolated struct ChapterTextIndexing: SearchIndexing {
  let index: ChapterTextIndex
  let reads: ContentReads

  func status() async throws(SearchIndexError) -> IndexStatus {
    try await index.status()
  }

  func rebuild(progress: @escaping @Sendable (IndexStatus) -> Void) async throws(SearchIndexError) -> IndexingReport {
    try await index.rebuild(from: reads, progress: progress)
  }
}

nonisolated protocol CatalogSearching: Sendable {
  func search(_ query: CatalogQuery) async throws(CatalogError) -> [CatalogSearchHit]
}

extension CatalogService: CatalogSearching {}

struct SearchContext {
  let library: any LibrarySearching
  let index: any SearchIndexing
  var catalogs: (any CatalogSearching)?
  let recent: RecentSearches
}

struct SearchHooks {
  let openReader: (_ novel: NovelID, _ anchor: ReadingAnchor?, _ words: String?) -> Void
  var openCatalogNovel: ((UUID, NovelID) -> Void)?
}

enum SearchArea: String, CaseIterable, Identifiable {
  case library
  case catalogs

  var id: Self { self }
}

nonisolated struct SearchKey: Hashable, Sendable {
  let text: String
  let area: String
}

@Observable
final class SearchModel {
  static let delay = Duration.milliseconds(250)
  static let limit = LibrarySearch.defaultLimit

  var text = ""
  var area = SearchArea.library
  /// Nil inside `.loaded` when the text holds no word that can be searched for, such as only punctuation.
  private(set) var results: Loadable<SearchResults?>?
  private(set) var catalogResults: Loadable<[CatalogSearchHit]>?
  private(set) var recent: [String]
  private(set) var indexStatus: IndexStatus?
  private(set) var rebuilding: IndexStatus?
  private(set) var isRebuilding = false
  private(set) var rebuildFailure: PresentedError?
  @ObservationIgnored let context: SearchContext
  @ObservationIgnored private var rebuild: Task<Void, Never>?

  init(context: SearchContext) {
    self.context = context
    recent = context.recent.load()
  }

  var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  var key: SearchKey { SearchKey(text: trimmed, area: area.rawValue) }

  var offersCatalogs: Bool { context.catalogs != nil }

  func run() async {
    let text = trimmed
    guard !text.isEmpty else {
      results = nil
      catalogResults = nil
      return
    }
    do {
      try await Task.sleep(for: Self.delay)
    } catch {
      return
    }
    switch area {
    case .library: await searchLibrary(text)
    case .catalogs: await searchCatalogs(text)
    }
  }

  private func searchLibrary(_ text: String) async {
    if results == nil { results = .loading }
    do throws(SearchIndexError) {
      let found = try await context.library.search(text, scope: .all, limit: Self.limit)
      guard !Task.isCancelled else { return }
      results = .loaded(found)
    } catch {
      guard !Task.isCancelled else { return }
      switch error {
      case .cancelled: return
      case .emptyQuery: results = .loaded(nil)
      default: results = .failed(LibraryErrors.presented(error))
      }
    }
  }

  private func searchCatalogs(_ text: String) async {
    guard let catalogs = context.catalogs else { return }
    if catalogResults == nil { catalogResults = .loading }
    do {
      let hits = try await catalogs.search(CatalogQuery(text: text, limit: CatalogQuery.maximumLimit))
      guard !Task.isCancelled else { return }
      catalogResults = .loaded(hits)
    } catch {
      guard !Task.isCancelled, !CatalogErrors.isCancellation(error) else { return }
      catalogResults = .failed(CatalogErrors.presented(error))
    }
  }

  func remember() {
    recent = context.recent.add(trimmed)
  }

  func reuse(_ search: String) {
    text = search
    recent = context.recent.add(search)
  }

  func clearRecent() {
    context.recent.clear()
    recent = []
  }

  func loadStatus() async {
    indexStatus = try? await context.index.status()
  }

  func startRebuild() {
    guard rebuild == nil else { return }
    isRebuilding = true
    rebuildFailure = nil
    let index = context.index
    rebuild = Task {
      let (events, sink) = AsyncStream<IndexStatus>.makeStream(bufferingPolicy: .bufferingNewest(1))
      let progress = Task { for await status in events { rebuilding = status } }
      do throws(SearchIndexError) {
        _ = try await index.rebuild { sink.yield($0) }
      } catch .cancelled {
      } catch {
        rebuildFailure = LibraryErrors.presented(error)
      }
      sink.finish()
      await progress.value
      rebuilding = nil
      isRebuilding = false
      rebuild = nil
      await loadStatus()
    }
  }

  func cancelRebuild() {
    rebuild?.cancel()
  }

  func settle() async {
    await rebuild?.value
  }
}
