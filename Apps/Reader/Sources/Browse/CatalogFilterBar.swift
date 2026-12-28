import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct CatalogFilterBar: View {
  @Binding var filters: CatalogFilters
  let facets: CatalogFacets
  @State private var isChoosing = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

  private var buttonsLayout: AnyLayout {
    isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Spacing.space2))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      buttonsLayout {
        Button {
          isChoosing = true
        } label: {
          Label {
            Text("Filters", tableName: "Browse")
          } icon: {
            Image(systemName: filters.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
          }
        }
        .buttonStyle(.shadowPlain)
        .accessibilityIdentifier(BrowseAccessibilityID.filters)
        .plainButtonAligned(to: .leading)
        if !isStacked { Spacer(minLength: 0) }
        if !filters.isEmpty {
          Button {
            filters = CatalogFilters()
          } label: {
            Text("Clear Filters", tableName: "Browse")
          }
          .buttonStyle(.shadowPlain)
          .accessibilityIdentifier(BrowseAccessibilityID.clearFilters)
          .plainButtonAligned(to: isStacked ? .leading : .trailing)
        }
      }
      if !filters.isEmpty { active }
    }
    .sheet(isPresented: $isChoosing) {
      NavigationStack { CatalogFilterSheet(filters: $filters, facets: facets) }
    }
  }

  private var active: some View {
    ShadowFlowLayout {
      ForEach(filters.genres, id: \.self) { genre in
        chip(Text(verbatim: genre.rawValue), key: "genre-\(genre.rawValue)") { filters.genres.removeAll { $0 == genre } }
      }
      ForEach(filters.tags, id: \.self) { tag in
        let title = Text(verbatim: tag).accessibilityLabel(Text("Tag: \(tag)", tableName: "Browse"))
        chip(title, systemImage: BrowseText.tagSymbol, key: "tag-\(tag)") { filters.tags.removeAll { $0 == tag } }
      }
      if let status = BrowseText.status(filters.status) { chip(status, key: "status") { filters.status = nil } }
      if let kind = filters.kind { chip(BrowseText.kind(kind), key: "kind") { filters.kind = nil } }
      if let length = filters.length { chip(BrowseText.length(length), key: "length") { filters.length = nil } }
      if let language = filters.language { chip(Text(verbatim: BrowseText.language(language)), key: "language") { filters.language = nil } }
      if let recency = filters.recency { chip(BrowseText.recency(recency), key: "recency") { filters.recency = nil } }
      if filters.sort != .relevance { chip(BrowseText.sort(filters.sort), key: "sort") { filters.sort = .relevance } }
    }
  }

  private func chip(_ title: Text, systemImage: String? = nil, key: String, remove: @escaping () -> Void) -> some View {
    ShadowTag(
      title, systemImage: systemImage, identifier: BrowseAccessibilityID.activeFilter(key), removeLabel: Text("Remove Filter", tableName: "Browse"), remove: remove)
  }
}

struct CatalogMoreFooter: View {
  let pager: CatalogPager

  var body: some View {
    if let listing = pager.listing?.value, listing.nextOffset != nil {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        Text("Showing \(listing.hits.count) of \(listing.total) novels", tableName: "Browse")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(BrowseAccessibilityID.shownCount)
        if let failure = pager.moreFailure {
          failure.text.shadowFont(.footnote).foregroundStyle(ShadowColor.dangerText).accessibilityIdentifier(BrowseAccessibilityID.moreFailure)
        }
        Button {
          Task { await pager.loadMore() }
        } label: {
          Text("Show More", tableName: "Browse")
        }
        .buttonStyle(.shadowBordered)
        .disabled(pager.isLoadingMore)
        .accessibilityIdentifier(BrowseAccessibilityID.showMore)
      }
    }
  }
}
