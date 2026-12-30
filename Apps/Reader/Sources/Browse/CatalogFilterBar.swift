import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowReading
import SwiftUI

struct CatalogFilterBar: View {
  private enum FilterSheet: Identifiable {
    case genres
    case more

    var id: Self { self }
  }

  @Binding var filters: CatalogFilters
  let facets: CatalogFacets
  let hasText: Bool
  @State private var sheet: FilterSheet?

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: Spacing.space2) {
        if !filters.isEmpty {
          pill(Text("Clear Filters", tableName: "Browse"), symbol: "xmark", isActive: false, identifier: BrowseAccessibilityID.clearFilters) { filters = CatalogFilters() }
        }
        menu(
          Text("Sort by", tableName: "Browse"), value: BrowseText.sort(shownSort), isActive: filters.sort != .relevance, identifier: BrowseAccessibilityID.filterSort,
          options: CatalogFilters.sorts(hasText: hasText),
          selection: Binding(get: { shownSort }, set: { filters.choose($0, hasText: hasText) }), option: { BrowseAccessibilityID.sortOption($0.rawValue) },
          title: BrowseText.sort)
        if !facets.genres.isEmpty || !facets.tags.isEmpty {
          pill(genreTitle, symbol: "chevron.down", isActive: !filters.genres.isEmpty, identifier: BrowseAccessibilityID.genres) { sheet = .genres }
            .accessibilityLabel(Text("Genre", tableName: "Browse"))
            .accessibilityValue(Text(verbatim: filters.genres.map(\.rawValue).joined(separator: ", ")))
        }
        menu(
          Text("Status", tableName: "Browse"), value: BrowseText.status(filters.status), isActive: filters.status != nil, identifier: BrowseAccessibilityID.filterStatus,
          options: [nil] + CatalogFilters.statuses, selection: $filters.status, option: { BrowseAccessibilityID.statusOption($0?.rawValue ?? "any") },
          title: { BrowseText.status($0) ?? Text("Any Status", tableName: "Browse") })
        menu(
          Text("Length", tableName: "Browse"), value: filters.length.map(BrowseText.length), isActive: filters.length != nil, identifier: BrowseAccessibilityID.filterLength,
          options: [nil] + CatalogLength.allCases, selection: $filters.length, option: { BrowseAccessibilityID.lengthOption($0?.rawValue ?? "any") },
          title: { $0.map(BrowseText.length) ?? Text("Any Length", tableName: "Browse") })
        removable
        pill(Text("Filters", tableName: "Browse"), symbol: "chevron.down", isActive: false, identifier: BrowseAccessibilityID.filters) { sheet = .more }
      }
    }
    .scrollIndicators(.hidden)
    .scrollsToPageEdges()
    .sheet(item: $sheet) { sheet in
      switch sheet {
      case .genres: CatalogGenreSheet(filters: $filters, facets: facets)
      case .more: CatalogFilterSheet(filters: $filters, facets: facets)
      }
    }
  }

  private var shownSort: CatalogSort { filters.shownSort(hasText: hasText) }

  private var genreTitle: Text {
    switch filters.genres.count {
    case 0: Text("Genre", tableName: "Browse")
    case 1: Text(verbatim: filters.genres[0].rawValue)
    default: Text("Genres: \(filters.genres.count)", tableName: "Browse")
    }
  }

  /// The filters chosen in a sheet that no pill of the row names.
  @ViewBuilder
  private var removable: some View {
    ForEach(filters.tags, id: \.self) { tag in
      let title = Text("\(Image(systemName: BrowseText.tagSymbol)) \(tag)", tableName: "Browse").accessibilityLabel(Text("Tag: \(tag)", tableName: "Browse"))
      removable(title, key: "tag-\(tag)") { filters.tags.removeAll { $0 == tag } }
    }
    if let kind = filters.kind { removable(BrowseText.kind(kind), key: "kind") { filters.kind = nil } }
    if let language = filters.language { removable(Text(verbatim: BrowseText.language(language)), key: "language") { filters.language = nil } }
    if let recency = filters.recency { removable(BrowseText.recency(recency), key: "recency") { filters.recency = nil } }
  }

  private func removable(_ title: Text, key: String, remove: @escaping () -> Void) -> some View {
    pill(title, symbol: "xmark", isActive: true, identifier: BrowseAccessibilityID.activeFilter(key), action: remove)
      .accessibilityHint(Text("Remove Filter", tableName: "Browse"))
  }

  private func pill(_ title: Text, symbol: String, isActive: Bool, identifier: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { FilterPillLabel(title: title, symbol: symbol) }
      .buttonStyle(ShadowButtonStyle(isActive ? .tinted : .bordered))
      .controlSize(.small)
      .accessibilityIdentifier(identifier)
  }

  private func menu<Value: Hashable>(
    _ label: Text, value: Text?, isActive: Bool, identifier: String, options: [Value], selection: Binding<Value>, option: @escaping (Value) -> String,
    title: @escaping (Value) -> Text
  ) -> some View {
    Menu {
      Group {
        ForEach(options, id: \.self) { value in
          ShadowMenuChoice(isSelected: selection.wrappedValue == value, identifier: option(value)) {
            selection.wrappedValue = value
          } title: {
            title(value)
          }
        }
      }
      .shadowMenuContent()
    } label: {
      FilterPillLabel(title: value ?? label, symbol: "chevron.down")
    }
    .menuStyle(.button)
    .buttonStyle(ShadowButtonStyle(isActive ? .tinted : .bordered))
    .controlSize(.small)
    .fixedSize()
    .accessibilityLabel(label)
    .accessibilityValue(value ?? Text(verbatim: ""))
    .accessibilityIdentifier(identifier)
  }
}

private struct FilterPillLabel: View {
  let title: Text
  let symbol: String

  var body: some View {
    HStack(spacing: Spacing.space1) {
      title.lineLimit(1)
      Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
    }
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
