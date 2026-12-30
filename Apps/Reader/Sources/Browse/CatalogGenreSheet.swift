import ReaderCore
import ShadowDesignSystem
import ShadowReading
import SwiftUI

struct CatalogGenreSheet: View {
  @Binding var filters: CatalogFilters
  let facets: CatalogFacets
  @State private var genres: [NovelGenre]
  @State private var tags: [String]
  @State private var showsTags = false
  @Environment(\.dismiss) private var dismiss

  init(filters: Binding<CatalogFilters>, facets: CatalogFacets) {
    _filters = filters
    self.facets = facets
    _genres = State(initialValue: filters.wrappedValue.genres)
    _tags = State(initialValue: filters.wrappedValue.tags)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if !facets.tags.isEmpty {
          ShadowGroupedSection {
            DisclosureGroup(isExpanded: $showsTags) {
              CatalogLabelChooser(
                prompt: Text("Find a tag", tableName: "Browse"), labels: facets.tags, selection: $tags, field: BrowseAccessibilityID.filterTagSearch,
                option: BrowseAccessibilityID.tagOption)
            } label: {
              HStack(spacing: Spacing.space2) {
                Text("Tags", tableName: "Browse")
                Spacer(minLength: 0)
                tagSummary.fontWeight(.regular).foregroundStyle(ShadowColor.textSecondary).lineLimit(1)
              }
            }
            .disclosureGroupStyle(.shadow)
            .accessibilityIdentifier(BrowseAccessibilityID.filterTags)
          }
        }
        ShadowGroupedSection {
          ForEach(facets.genres, id: \.label) { item in
            if let genre = NovelGenre(rawValue: item.label) { row(genre, count: item.count) }
          }
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .shadowSheetHeader(
      Text("Genre", tableName: "Browse"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Browse"), identifier: BrowseAccessibilityID.genreCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Apply", tableName: "Browse"), submitShortcut: true, identifier: BrowseAccessibilityID.genreApply) {
        filters.genres = genres
        filters.tags = tags
        dismiss()
      }
    )
    .shadowSheetStyle(.partial)
    #if os(macOS)
      .frame(minWidth: 420, minHeight: 520)
    #endif
  }

  private var tagSummary: Text {
    tags.isEmpty ? Text("Any", tableName: "Browse") : Text(verbatim: tags.joined(separator: ", "))
  }

  private func row(_ genre: NovelGenre, count: Int) -> some View {
    let isChosen = genres.contains(genre)
    return Button {
      if isChosen { genres.removeAll { $0 == genre } } else { genres.append(genre) }
    } label: {
      ShadowListRow(
        title: Text(verbatim: genre.rawValue), value: Text(count, format: .number),
        trailing: Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(ShadowColor.accentText).opacity(isChosen ? 1 : 0).accessibilityHidden(true))
    }
    .buttonStyle(.shadowRow)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
    .accessibilityIdentifier(BrowseAccessibilityID.genreOption(genre.rawValue))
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
  let prompt: Text
  let labels: [CatalogLabelCount]
  @Binding var selection: [String]
  let field: String
  let option: (String) -> String
  @State private var search = ""
  @FocusState private var isSearching: Bool

  var body: some View {
    let shown = CatalogLabels.shown(labels, matching: search, selection: selection)
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if labels.count > CatalogLabels.shownLimit {
        TextField(text: $search, prompt: prompt.shadowPrompt()) { prompt }
          .focused($isSearching)
          .shadowField(isFocused: isSearching, identifier: field)
      }
      CatalogLabelTags(labels: shown, selection: $selection, option: option)
    }
  }
}

private struct CatalogLabelTags: View {
  let labels: [CatalogLabelCount]
  @Binding var selection: [String]
  let option: (String) -> String

  var body: some View {
    ShadowFlowLayout {
      ForEach(labels, id: \.label) { item in
        ShadowTag(BrowseText.label(item), systemImage: BrowseText.tagSymbol, identifier: option(item.label), isSelected: isSelected(item.label))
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
