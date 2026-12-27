import Foundation
import ReaderCore
import ShadowAppShell
import Synchronization
import Testing

@testable import Reader

private nonisolated final class PagedCatalogs: CatalogSearching {
  private let source = UUID()
  private let failing = Mutex(false)
  private let asked = Mutex<[CatalogQuery]>([])
  let count: Int
  let size: Int

  init(count: Int, size: Int) {
    self.count = count
    self.size = size
  }

  var queries: [CatalogQuery] { asked.withLock { $0 } }

  func setFailing(_ fails: Bool) { failing.withLock { $0 = fails } }

  func page(_ query: CatalogQuery) async throws(CatalogError) -> CatalogPage {
    asked.withLock { $0.append(query) }
    if failing.withLock({ $0 }) { throw .transport(URLError(.timedOut)) }
    let range = query.offset..<min(query.offset + size, count)
    let hits = range.compactMap { index -> CatalogSearchHit? in
      guard let novel = NovelID("n-\(index)"), let path = CatalogPath("novels/n-\(index).json") else { return nil }
      return CatalogSearchHit(source: source, entry: ShardEntry(id: novel, revision: "r", title: "Novel \(index)", chapters: 1, novel: path), score: 0)
    }
    return CatalogPage(hits: hits, total: count, nextOffset: range.upperBound < count ? range.upperBound : nil)
  }

  func facets(source: UUID?) async throws(CatalogError) -> CatalogFacets { .empty }
}

@Suite("CatalogPager", TestTimeLimit.standard)
@MainActor
struct CatalogPagerTests {
  @Test("should add each page to the ones shown until the last")
  func shouldPage() async throws {
    let catalogs = PagedCatalogs(count: 5, size: 2)
    let pager = CatalogPager(catalogs: catalogs)
    await pager.load(CatalogQuery(text: "novel"))
    #expect(pager.listing?.value?.hits.count == 2)
    #expect(pager.listing?.value?.total == 5)
    await pager.loadMore()
    await pager.loadMore()
    #expect(pager.listing?.value?.hits.map(\.entry.title) == (0..<5).map { "Novel \($0)" })
    #expect(pager.listing?.value?.nextOffset == nil)
    await pager.loadMore()
    #expect(catalogs.queries.map(\.offset) == [0, 2, 4])
    #expect(catalogs.queries.allSatisfy { $0.text == "novel" })
  }

  @Test("should keep what is shown when the next page fails, then go on from there")
  func shouldKeepShownOnFailure() async throws {
    let catalogs = PagedCatalogs(count: 3, size: 2)
    let pager = CatalogPager(catalogs: catalogs)
    await pager.load(CatalogQuery())
    catalogs.setFailing(true)
    await pager.loadMore()
    #expect(pager.moreFailure != nil)
    #expect(pager.listing?.value?.hits.count == 2)
    catalogs.setFailing(false)
    await pager.loadMore()
    #expect(pager.moreFailure == nil)
    #expect(pager.listing?.value?.hits.count == 3)
  }

  @Test("should start over from the first page for a new query")
  func shouldStartOver() async throws {
    let catalogs = PagedCatalogs(count: 5, size: 2)
    let pager = CatalogPager(catalogs: catalogs)
    await pager.load(CatalogQuery(text: "a"))
    await pager.loadMore()
    await pager.load(CatalogQuery(text: "b"))
    #expect(pager.listing?.value?.hits.count == 2)
    pager.clear()
    #expect(pager.listing == nil)
  }

  @Test("should keep a chosen label in view past the limit and whatever the search text")
  func shouldShowChosenLabels() {
    let labels = (0..<60).map { CatalogLabelCount(label: "tag \($0)", count: 60 - $0) }
    let first = CatalogLabels.shown(labels, matching: "", selection: ["tag 59"])
    #expect(first.count == CatalogLabels.shownLimit + 1)
    #expect(first.first == labels[59])
    #expect(CatalogLabels.shown(labels, matching: "TAG 58", selection: ["tag 3", "gone"]).map(\.label) == ["tag 3", "gone", "tag 58"])
  }
}

@Suite("Searching catalogs", TestTimeLimit.standard)
@MainActor
struct CatalogSearchModelTests {
  @Test("should search by filters alone in the catalogs, and never in the library")
  func shouldSearchByFilters() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let catalogs = PagedCatalogs(count: 1, size: 2)
    let library = RecordingLibrarySearch()
    let model = SearchModel(
      context: SearchContext(
        library: library, index: ScriptedIndex(stores: harness.stores), catalogs: catalogs, recent: RecentSearches(defaults: harness.defaults)))
    model.filters.genres = [.mystery]
    #expect(model.isIdle)
    await model.run()
    #expect(catalogs.queries.isEmpty)

    model.area = .catalogs
    await model.run()
    #expect(catalogs.queries.map(\.genres) == [[.mystery]])
    #expect(model.catalogResults?.listing?.value?.hits.count == 1)
    #expect(library.texts.isEmpty)

    model.filters = CatalogFilters()
    await model.run()
    #expect(model.catalogResults?.listing == nil)
  }
}
