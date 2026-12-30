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
          Text("Format", tableName: "Browse"), $draft.kind, [nil] + CatalogFilters.kinds, identifier: BrowseAccessibilityID.filterKind,
          option: { BrowseAccessibilityID.kindOption($0?.rawValue ?? "any") }, title: { $0.map(BrowseText.kind) ?? Text("Any Format", tableName: "Browse") })
        if !facets.languages.isEmpty {
          choice(
            Text("Language", tableName: "Browse"), $draft.language, [nil] + facets.languages, identifier: BrowseAccessibilityID.filterLanguage,
            option: { BrowseAccessibilityID.languageOption($0 ?? "any") },
            title: { $0.map { Text(verbatim: BrowseText.language($0)) } ?? Text("Any Language", tableName: "Browse") })
        }
        choice(
          Text("Updated", tableName: "Browse"), $draft.recency, [nil] + CatalogRecency.allCases, identifier: BrowseAccessibilityID.filterRecency,
          option: { BrowseAccessibilityID.recencyOption($0?.rawValue ?? "any") }, title: { $0.map(BrowseText.recency) ?? Text("Any Time", tableName: "Browse") })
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

  private func choice<Value: Hashable>(
    _ label: Text, _ selection: Binding<Value>, _ options: [Value], identifier: String, option: @escaping (Value) -> String, title: @escaping (Value) -> Text
  ) -> some View {
    SettingsField(label: label) {
      CatalogPicker(label: label, selection: selection, options: options, identifier: identifier, optionIdentifier: option, title: title)
    }
  }
}
