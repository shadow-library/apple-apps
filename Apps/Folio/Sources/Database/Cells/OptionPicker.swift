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
  @State private var asked = Asked()
  /// The most the list has needed, so that a popover grows with what is loaded and holds still while the list narrows.
  @State private var height: CGFloat = 0
  @FocusState private var isFocused: Bool
  @Environment(\.isInDatabasePopover) private var isInPopover

  private enum Highlight: Hashable {
    case item(ID)
    case new
  }

  /// A key pressed in the field, answered by `onChange`: the field's own actions keep the list of the last keystroke, and rows of a database arrive after it.
  private struct Asked: Equatable {
    var count = 0
    var step: Int?

    func next(_ step: Int?) -> Asked { Asked(count: count + 1, step: step) }
  }

  var body: some View {
    VStack(spacing: 0) {
      TextField(text: $search, prompt: prompt.shadowPrompt()) { prompt }
        .textFieldStyle(.plain)
        .focused($isFocused)
        .autocorrectionDisabled()
        .onSubmit { asked = asked.next(nil) }
        .onKeyPress(.downArrow) { ask(step: 1) }
        .onKeyPress(.upArrow) { ask(step: -1) }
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
      .frame(height: isInPopover ? height : nil)
      .frame(maxHeight: isInPopover ? nil : .infinity)
      .onChange(of: neededHeight, initial: true) { _, needed in height = max(height, needed) }
    }
    .shadowFont(.body)
    .takesCaret($isFocused)
    .onChange(of: search) { highlighted = nil }
    .onChange(of: asked) { _, asked in if let step = asked.step { move(step) } else { chooseHighlighted() } }
  }

  private var neededHeight: CGFloat {
    let lines = max(places.count, 1) + (hasMore ? 1 : 0)
    let line = ShadowDensity.current == .touch ? ShadowMetrics.rowTouch : ShadowMetrics.rowMac
    return min(CGFloat(lines) * (line + Spacing.space05) + Spacing.space3, 280)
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

  private func ask(step: Int) -> KeyPress.Result {
    asked = asked.next(step)
    return .handled
  }

  private func move(_ step: Int) {
    let places = places
    guard !places.isEmpty else { return }
    let index = highlighted.flatMap(places.firstIndex)
    highlighted = places[index.map { min(max($0 + step, 0), places.count - 1) } ?? (step > 0 ? 0 : places.count - 1)]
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
