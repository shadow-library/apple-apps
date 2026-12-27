import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Chooses among an option list, a tag list or the rows of a database: a field that narrows the list, arrow keys and Return, and a way to make what is missing.
struct ChoiceList<ID: Hashable, RowLabel: View>: View {
  struct Item: Identifiable {
    let id: ID
    /// What VoiceOver says; the row draws more.
    let name: String
    let key: String
  }

  let prompt: Text
  @Binding var search: String
  let items: [Item]
  let chosen: Set<ID>
  var isLoading = false
  var hasMore = false
  /// Offered while the words name nothing in the list; nil offers nothing.
  var newItem: String?
  let choose: (ID) -> Void
  let make: (String) -> Void
  @ViewBuilder let label: (ID) -> RowLabel
  @State private var highlighted: Highlight?
  @FocusState private var isFocused: Bool
  @Environment(\.isInDatabasePopover) private var isInPopover

  private enum Highlight: Hashable {
    case item(ID)
    case new
  }

  var body: some View {
    VStack(spacing: 0) {
      TextField(text: $search, prompt: prompt.shadowPrompt()) { prompt }
        .textFieldStyle(.plain)
        .focused($isFocused)
        .autocorrectionDisabled()
        .onSubmit(chooseHighlighted)
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-1) }
        .shadowField(isFocused: isFocused, identifier: DatabaseAccessibilityID.choiceSearch)
        .padding(Spacing.space3)
      ScrollViewReader { scroll in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: Spacing.space05) {
            ForEach(items) { row($0) }
            if let newItem { newRow(newItem) }
            if items.isEmpty, newItem == nil, !isLoading {
              Text(search.isEmpty ? "Nothing to choose from yet" : "Nothing found", tableName: "Database")
                .foregroundStyle(ShadowColor.textSecondary)
                .padding(Spacing.space3)
            }
            if hasMore {
              Text("Type to find more", tableName: "Database").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).padding(Spacing.space3)
            }
          }
          .padding(.horizontal, Spacing.space2)
          .padding(.bottom, Spacing.space2)
        }
        .onChange(of: highlighted) { _, place in if let place { scroll.scrollTo(place) } }
      }
      .frame(maxHeight: isInPopover ? 280 : .infinity)
    }
    .shadowFont(.body)
    .onAppear { isFocused = true }
    .onChange(of: search) { highlighted = nil }
  }

  private func row(_ item: Item) -> some View {
    let isChosen = chosen.contains(item.id)
    return Button {
      choose(item.id)
    } label: {
      HStack(spacing: Spacing.space2) {
        label(item.id)
        Spacer(minLength: Spacing.space2)
        if isChosen { Image(systemName: "checkmark").foregroundStyle(ShadowColor.accentText) }
      }
      .choiceRow(isHighlighted: highlighted == .item(item.id))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(verbatim: item.name))
    .accessibilityAddTraits(isChosen ? .isSelected : [])
    .accessibilityIdentifier(DatabaseAccessibilityID.choice(item.key))
    .id(Highlight.item(item.id))
  }

  private func newRow(_ name: String) -> some View {
    Button {
      make(name)
    } label: {
      HStack(spacing: Spacing.space2) {
        Image(systemName: "plus").foregroundStyle(ShadowColor.textSecondary)
        Text("Create “\(name)”", tableName: "Database").lineLimit(2).multilineTextAlignment(.leading)
        Spacer(minLength: 0)
      }
      .choiceRow(isHighlighted: highlighted == .new)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(DatabaseAccessibilityID.choiceCreate)
    .id(Highlight.new)
  }

  private var places: [Highlight] { items.map { .item($0.id) } + (newItem == nil ? [] : [.new]) }

  private func move(_ step: Int) -> KeyPress.Result {
    let places = places
    guard !places.isEmpty else { return .handled }
    let index = highlighted.flatMap(places.firstIndex)
    highlighted = places[index.map { min(max($0 + step, 0), places.count - 1) } ?? (step > 0 ? 0 : places.count - 1)]
    return .handled
  }

  /// Return takes the marked row, and without one the first that matches what was typed.
  private func chooseHighlighted() {
    isFocused = true
    switch highlighted ?? (search.isEmpty ? nil : places.first) {
    case .item(let id): choose(id)
    case .new: if let newItem { make(newItem) }
    case nil: break
    }
  }
}

extension View {
  func choiceRow(isHighlighted: Bool) -> some View {
    padding(.horizontal, Spacing.space2)
      .frame(maxWidth: .infinity, minHeight: ShadowDensity.current == .touch ? ShadowMetrics.rowTouch : ShadowMetrics.rowMac, alignment: .leading)
      .background(isHighlighted ? ShadowColor.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .contentShape(Rectangle())
  }
}
