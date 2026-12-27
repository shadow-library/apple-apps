import Foundation
import Observation
import ReaderCore
import ShadowAppShell

nonisolated protocol CatalogSearching: Sendable {
  func page(_ query: CatalogQuery) async throws(CatalogError) -> CatalogPage
  func facets(source: UUID?) async throws(CatalogError) -> CatalogFacets
}

extension CatalogService: CatalogSearching {}

nonisolated struct CatalogListing: Equatable, Sendable {
  private(set) var hits: [CatalogSearchHit]
  private(set) var total: Int
  private(set) var nextOffset: Int?

  init(_ page: CatalogPage) {
    hits = page.hits
    total = page.total
    nextOffset = page.nextOffset
  }

  /// A refresh between two pages can move a novel already shown onto the next one.
  mutating func append(_ page: CatalogPage) {
    let shown = Set(hits.map(\.rowKey))
    hits += page.hits.filter { !shown.contains($0.rowKey) }
    total = page.total
    nextOffset = page.nextOffset
  }
}

@Observable
final class CatalogPager {
  private(set) var listing: Loadable<CatalogListing>?
  private(set) var isLoadingMore = false
  private(set) var moreFailure: PresentedError?
  @ObservationIgnored private let catalogs: any CatalogSearching
  @ObservationIgnored private var query: CatalogQuery?
  @ObservationIgnored private var generation = 0

  init(catalogs: any CatalogSearching) {
    self.catalogs = catalogs
  }

  func load(_ query: CatalogQuery) async {
    if listing == nil { listing = .loading }
    do throws(CatalogError) {
      let page = try await catalogs.page(query)
      guard !Task.isCancelled else { return }
      show(.loaded(CatalogListing(page)), for: query)
    } catch {
      guard !Task.isCancelled, !CatalogErrors.isCancellation(error) else { return }
      show(.failed(CatalogErrors.presented(error)), for: nil)
    }
  }

  func loadMore() async {
    guard !isLoadingMore, var query, case .loaded(var shown) = listing, let offset = shown.nextOffset else { return }
    let started = generation
    query.offset = offset
    isLoadingMore = true
    moreFailure = nil
    do throws(CatalogError) {
      let page = try await catalogs.page(query)
      guard started == generation else { return }
      shown.append(page)
      listing = .loaded(shown)
    } catch {
      guard started == generation else { return }
      if !CatalogErrors.isCancellation(error) { moreFailure = CatalogErrors.presented(error) }
    }
    isLoadingMore = false
  }

  func clear() {
    show(nil, for: nil)
  }

  private func show(_ listing: Loadable<CatalogListing>?, for query: CatalogQuery?) {
    generation += 1
    self.listing = listing
    self.query = query
    isLoadingMore = false
    moreFailure = nil
  }
}
