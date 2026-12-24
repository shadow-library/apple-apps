import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The templates that fit, with a search field that keeps the keyboard: arrows go through the list and Return makes the chosen one.
struct TemplatePickerList: View {
  let model: TemplatePickerModel
  /// Off where choosing leaves the list, since every step would.
  let choosesWithArrows: Bool
  var focus: FocusState<String?>.Binding

  /// No question can have this name, since names hold no spaces.
  static let searchFocus = "search field"

  var body: some View {
    @Bindable var model = model
    VStack(spacing: 0) {
      search($model.search)
        .padding(.horizontal, Spacing.space4)
        .padding(.vertical, Spacing.space3)
      switch model.library.state {
      case .loading: ShadowLoading(Text("Loading templates", tableName: "Templates"))
      case .failed(let error):
        ShadowContentUnavailable(
          Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: TemplatesAccessibilityID.pickerFailed
        )
        .frame(maxHeight: .infinity)
      case .loaded: list
      }
    }
    #if os(macOS)
      .task { if model.chosen == nil { focus.wrappedValue = Self.searchFocus } }
    #endif
  }

  private func search(_ text: Binding<String>) -> some View {
    TextField(text: text, prompt: Text("Search templates", tableName: "Templates")) { Text("Search templates", tableName: "Templates") }
      .labelsHidden()
      .focused(focus, equals: Self.searchFocus)
      .autocorrectionDisabled()
      .submitLabel(.done)
      .onKeyPress(.downArrow) { step(1) }
      .onKeyPress(.upArrow) { step(-1) }
      .shadowField(isFocused: focus.wrappedValue == Self.searchFocus, identifier: TemplatesAccessibilityID.pickerSearch) {
        Image(systemName: "magnifyingglass").accessibilityHidden(true)
      } trailing: {
        EmptyView()
      }
  }

  @ViewBuilder
  private var list: some View {
    let sections = model.sections
    if sections.isEmpty {
      ShadowContentUnavailable(
        Text("No templates found", tableName: "Templates"), kind: .noResults, message: Text("Try other words.", tableName: "Templates"),
        identifier: TemplatesAccessibilityID.pickerNoResults
      )
      .frame(maxHeight: .infinity)
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: Spacing.space05) {
            ForEach(sections) { section in
              title(of: section.kind)
                .shadowFont(.footnote)
                .foregroundStyle(ShadowColor.textSecondary)
                .padding(.horizontal, Spacing.space2)
                .padding(.top, Spacing.space3)
                .accessibilityAddTraits(.isHeader)
              ForEach(section.entries) { entry in row(entry, in: section.kind) }
            }
          }
          .padding(.horizontal, Spacing.space2)
          .padding(.bottom, Spacing.space4)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: model.chosen) { _, chosen in
          guard let chosen, let section = sections.first(where: { $0.entries.contains { $0.choice == chosen } }) else { return }
          proxy.scrollTo(RowID(kind: section.kind, choice: chosen))
        }
      }
    }
  }

  /// A recent template stands in the list twice, so its choice alone does not name its row.
  private struct RowID: Hashable {
    let kind: TemplateEntrySection.Kind
    let choice: TemplateChoice
  }

  private func row(_ entry: TemplateEntry, in kind: TemplateEntrySection.Kind) -> some View {
    let isChosen = entry.choice == model.chosen
    return Button {
      model.choose(entry.choice)
    } label: {
      TemplateEntryRow(entry: entry, isChosen: isChosen)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
    .accessibilityIdentifier(TemplatesAccessibilityID.pickerRow(entry.choice, in: kind))
    .id(RowID(kind: kind, choice: entry.choice))
  }

  private func title(of kind: TemplateEntrySection.Kind) -> Text {
    switch kind {
    case .recent: Text("Used last", tableName: "Templates")
    case .rows: Text("For this database", tableName: "Templates")
    case .own: Text("My templates", tableName: "Templates")
    case .blocks: Text("Reusable blocks", tableName: "Templates")
    case .gallery: Text("Built in", tableName: "Templates")
    }
  }

  private func step(_ offset: Int) -> KeyPress.Result {
    var choices = [TemplateChoice]()
    for entry in model.sections.flatMap(\.entries) where !choices.contains(entry.choice) { choices.append(entry.choice) }
    guard choosesWithArrows, !choices.isEmpty else { return .ignored }
    let current = model.chosen.flatMap { choices.firstIndex(of: $0) }
    let next = current.map { min(max($0 + offset, 0), choices.count - 1) } ?? (offset > 0 ? 0 : choices.count - 1)
    model.choose(choices[next])
    return .handled
  }
}

private struct TemplateEntryRow: View {
  let entry: TemplateEntry
  let isChosen: Bool
  @State private var isHovered = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
      PageIconView(icon: entry.icon, variant: entry.variant.pageVariant).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Spacing.space1 }
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: TemplateWords.name(entry.name)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
        if !entry.summary.isEmpty { Text(verbatim: entry.summary).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(2) }
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, Spacing.space2)
    .padding(.vertical, Spacing.space2)
    .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
    .background(isChosen ? ShadowColor.accentSoft : isHovered ? ShadowColor.bgHover : .clear, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .accessibilityElement(children: .combine)
  }
}
