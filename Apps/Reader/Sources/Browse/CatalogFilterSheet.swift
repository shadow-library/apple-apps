import ReaderCore
import ShadowDesignSystem
import ShadowReading
import SwiftUI

struct CatalogFilterSheet: View {
  @Binding var filters: CatalogFilters
  let facets: CatalogFacets
  @State private var draft: CatalogFilters
  @Environment(\.dismiss) private var dismiss

  init(filters: Binding<CatalogFilters>, facets: CatalogFacets) {
    _filters = filters
    self.facets = facets
    _draft = State(initialValue: filters.wrappedValue)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        choice(
          Text("Sort by", tableName: "Browse"), $draft.sort, CatalogSort.allCases, identifier: BrowseAccessibilityID.filterSort,
          option: { BrowseAccessibilityID.sortOption($0.rawValue) }, title: BrowseText.sort)
        if !facets.genres.isEmpty {
          SettingsField(label: Text("Genres", tableName: "Browse")) {
            CatalogLabelTags(labels: facets.genres, selection: genres, option: BrowseAccessibilityID.genreOption)
          }
        }
        choice(
          Text("Status", tableName: "Browse"), $draft.status, [nil] + CatalogFilters.statuses, identifier: BrowseAccessibilityID.filterStatus,
          option: { BrowseAccessibilityID.statusOption($0?.rawValue ?? "any") }, title: { BrowseText.status($0) ?? Text("Any Status", tableName: "Browse") })
        choice(
          Text("Format", tableName: "Browse"), $draft.kind, [nil] + CatalogFilters.kinds, identifier: BrowseAccessibilityID.filterKind,
          option: { BrowseAccessibilityID.kindOption($0?.rawValue ?? "any") }, title: { $0.map(BrowseText.kind) ?? Text("Any Format", tableName: "Browse") })
        choice(
          Text("Length", tableName: "Browse"), $draft.length, [nil] + CatalogLength.allCases, identifier: BrowseAccessibilityID.filterLength,
          option: { BrowseAccessibilityID.lengthOption($0?.rawValue ?? "any") }, title: { $0.map(BrowseText.length) ?? Text("Any Length", tableName: "Browse") })
        if !facets.languages.isEmpty {
          choice(
            Text("Language", tableName: "Browse"), $draft.language, [nil] + facets.languages, identifier: BrowseAccessibilityID.filterLanguage,
            option: { BrowseAccessibilityID.languageOption($0 ?? "any") },
            title: { $0.map { Text(verbatim: BrowseText.language($0)) } ?? Text("Any Language", tableName: "Browse") })
        }
        choice(
          Text("Updated", tableName: "Browse"), $draft.recency, [nil] + CatalogRecency.allCases, identifier: BrowseAccessibilityID.filterRecency,
          option: { BrowseAccessibilityID.recencyOption($0?.rawValue ?? "any") }, title: { $0.map(BrowseText.recency) ?? Text("Any Time", tableName: "Browse") })
        if !facets.tags.isEmpty {
          CatalogLabelChooser(
            title: Text("Tags", tableName: "Browse"), prompt: Text("Find a tag", tableName: "Browse"), labels: facets.tags, selection: $draft.tags,
            field: BrowseAccessibilityID.filterTagSearch, option: BrowseAccessibilityID.tagOption)
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .shadowSheetHeader(
      Text("Filters", tableName: "Browse"),
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Browse"), identifier: BrowseAccessibilityID.filterCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Apply", tableName: "Browse"), submitShortcut: true, identifier: BrowseAccessibilityID.filterApply) {
        filters = draft
        dismiss()
      }
    )
    .shadowSheetStyle(.form)
  }

  private var genres: Binding<[String]> {
    Binding {
      draft.genres.map(\.rawValue)
    } set: { names in
      draft.genres = names.compactMap(NovelGenre.init(rawValue:))
    }
  }

  private func choice<Value: Hashable>(
    _ label: Text, _ selection: Binding<Value>, _ options: [Value], identifier: String, option: @escaping (Value) -> String, title: @escaping (Value) -> Text
  ) -> some View {
    SettingsField(label: label) {
      CatalogPicker(label: label, selection: selection, options: options, identifier: identifier, optionIdentifier: option, title: title)
    }
  }
}

nonisolated enum CatalogLabels {
  static let shownLimit = 40

  /// What is chosen always shows, even past the limit or when the search text leaves it out.
  static func shown(_ labels: [CatalogLabelCount], matching text: String, selection: [String]) -> [CatalogLabelCount] {
    let search = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let chosen = selection.map { label in labels.first { $0.label == label } ?? CatalogLabelCount(label: label, count: 0) }
    let others = labels.lazy.filter { !selection.contains($0.label) && (search.isEmpty || $0.label.localizedStandardContains(search)) }
    return chosen + others.prefix(shownLimit)
  }
}

private struct CatalogLabelChooser: View {
  let title: Text
  let prompt: Text
  let labels: [CatalogLabelCount]
  @Binding var selection: [String]
  let field: String
  let option: (String) -> String
  @State private var search = ""
  @FocusState private var isSearching: Bool

  var body: some View {
    let shown = CatalogLabels.shown(labels, matching: search, selection: selection)
    SettingsField(label: title) {
      if labels.count > CatalogLabels.shownLimit {
        TextField(text: $search, prompt: prompt.shadowPrompt()) { prompt }
          .focused($isSearching)
          .shadowField(isFocused: isSearching, identifier: field)
      }
      CatalogLabelTags(labels: shown, symbol: BrowseText.tagSymbol, selection: $selection, option: option)
    }
  }
}

private struct CatalogLabelTags: View {
  let labels: [CatalogLabelCount]
  var symbol: String?
  @Binding var selection: [String]
  let option: (String) -> String

  var body: some View {
    ShadowFlowLayout {
      ForEach(labels, id: \.label) { item in
        ShadowTag(BrowseText.label(item), systemImage: symbol, identifier: option(item.label), isSelected: isSelected(item.label))
      }
    }
  }

  private func isSelected(_ label: String) -> Binding<Bool> {
    Binding {
      selection.contains(label)
    } set: { selected in
      selection.removeAll { $0 == label }
      if selected { selection.append(label) }
    }
  }
}
