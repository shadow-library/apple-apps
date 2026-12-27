import FolioCore
import Observation
import ShadowDesignSystem
import SwiftUI

/// A page's tags as chips, and a field to add one by typing its name.
struct PageTagsField: View {
  let page: PageID
  /// A sheet that is only about tags begins with the field.
  var isAlwaysEditing = false
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View { PageTagsEditor(model: PageTagsModel(page: page, services: services, window: window), isAlwaysEditing: isAlwaysEditing).id(page) }
}

@MainActor
@Observable
final class PageTagsModel {
  let page: PageID
  private(set) var tags: [TagRecord] = []
  private(set) var isLoaded = false
  /// What the field holds: see `EmptyFieldText`.
  var raw = EmptyFieldText.empty
  var highlighted: Int?
  /// The last tag is marked first, and goes with the next Backspace.
  private(set) var isLastMarked = false
  let work = SheetWork()
  @ObservationIgnored let services: FolioServices
  @ObservationIgnored let window: FolioWindowModel

  init(page: PageID, services: FolioServices, window: FolioWindowModel) {
    self.page = page
    self.services = services
    self.window = window
  }

  var text: String { EmptyFieldText.text(in: raw) }
  private var writes: TagWrites { TagWrites(services.workspace) }

  var suggestions: TagSuggestions { TagSuggestions(for: text, in: services.library.tags, without: Set(tags.map(\.id))) }

  func observe() async {
    let page = page
    let changes = services.workspace.observe([.tag, .pageTag]) { reads in
      try reads.pageTags(of: page).sorted { ($0.addedAt, $0.tag) < ($1.addedAt, $1.tag) }.compactMap { try reads.tag($0.tag) }
    }
    do {
      for try await tags in changes {
        self.tags = tags
        isLoaded = true
      }
    } catch is CancellationError {
      return
    } catch {
      work.failure = FolioErrors.presented(error)
    }
  }

  func submit() {
    let suggestions = suggestions
    guard let index = highlighted ?? suggestions.best, suggestions.rows.indices.contains(index) else { return clear() }
    take(suggestions.rows[index])
  }

  func take(_ row: TagSuggestions.Row) {
    let page = page
    clear()
    work.add { [writes] in
      switch row {
      case .tag(let tag): try await writes.add(tag.id, to: [page])
      case .create(let name): try await writes.add(try await writes.create(name), to: [page])
      }
    }
  }

  func remove(_ tag: TagRecord) {
    let page = page
    isLastMarked = false
    work.add { [writes] in try await writes.remove(tag.id, from: [page]) }
  }

  func setColor(_ color: FolioColor, of tag: TagRecord) { work.add { [writes] in try await writes.setColor(color, of: tag.id) } }

  func moveHighlight(by step: Int) -> Bool {
    let count = suggestions.rows.count
    guard count > 0 else { return false }
    let start = highlighted ?? suggestions.best ?? (step > 0 ? -1 : count)
    highlighted = (start + step + count) % count
    return true
  }

  func clear() {
    raw = EmptyFieldText.empty
    highlighted = nil
    isLastMarked = false
  }

  func rawChanged(from old: String) {
    guard raw != old else { return }
    if EmptyFieldText.isBackspace(raw, after: old) {
      if isLastMarked, let last = tags.last { remove(last) } else { isLastMarked = !tags.isEmpty }
      raw = EmptyFieldText.empty
      return
    }
    highlighted = nil
    let text = text
    if !text.isEmpty { isLastMarked = false }
    if text.hasSuffix(",") {
      raw = EmptyFieldText.raw(for: String(text.dropLast()))
      submit()
      return
    }
    // Only an empty field is touched: what is being composed with an input method must stay as it is.
    if raw.isEmpty { raw = EmptyFieldText.empty }
  }
}

private struct PageTagsEditor: View {
  @State private var model: PageTagsModel
  let isAlwaysEditing: Bool
  @State private var isEditing: Bool
  @FocusState private var isFocused: Bool

  init(model: PageTagsModel, isAlwaysEditing: Bool) {
    _model = State(initialValue: model)
    self.isAlwaysEditing = isAlwaysEditing
    _isEditing = State(initialValue: isAlwaysEditing)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: ShadowDensity.current == .touch ? 0 : Spacing.space1) {
        ForEach(model.tags) { tag in chip(tag) }
        if isEditing { field.shadowFlowFill() } else if model.isLoaded { addButton }
      }
      if isEditing { suggestions }
    }
    .task { await model.observe() }
    .onChange(of: model.raw) { old, _ in model.rawChanged(from: old) }
    .onChange(of: isFocused) { _, focused in
      guard !focused else { return }
      model.clear()
      if !isAlwaysEditing { isEditing = false }
    }
    .failureAlert(model.work)
  }

  private func chip(_ tag: TagRecord) -> some View {
    let isMarked = model.isLastMarked && tag.id == model.tags.last?.id
    return Menu {
      Group {
        Button {
          model.window.navigator.sheet = nil
          model.window.navigator.push(.tag(tag.id))
        } label: {
          Label(title: { Text("Show Pages with This Tag", tableName: "Workspace") }, icon: { Image(systemName: "tag") })
        }
        .accessibilityIdentifier(LibraryAccessibilityID.chipOpen)
        Menu {
          if tag.hasUnknownColor { NewerMenuChoice() }
          ForEach(FolioColor.allCases, id: \.self) { color in
            ShadowMenuChoice(isSelected: tag.color == color && !tag.hasUnknownColor, identifier: LibraryAccessibilityID.chipColor(color.rawValue)) {
              model.setColor(color, of: tag)
            } title: {
              Text(FolioPalette.name(color))
            }
          }
        } label: {
          Label(title: { Text("Color", tableName: "Workspace") }, icon: { Image(systemName: "paintpalette") })
        }
        .accessibilityIdentifier(LibraryAccessibilityID.chipColors)
        Button(role: .destructive) {
          model.remove(tag)
        } label: {
          Label(title: { Text("Remove Tag", tableName: "Workspace") }, icon: { Image(systemName: "tag.slash") })
        }
        .accessibilityIdentifier(LibraryAccessibilityID.chipRemove)
      }
      .shadowMenuContent()
    } label: {
      ColorChip(title: tag.name, color: tag.color)
        .overlay {
          if isMarked { RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).strokeBorder(ShadowColor.focusRing, lineWidth: 2) }
        }
        .frame(minHeight: Self.lineHeight)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .accessibilityAction(named: Text("Remove Tag", tableName: "Workspace")) { model.remove(tag) }
    .accessibilityIdentifier(LibraryAccessibilityID.chip(tag.id))
  }

  private var addButton: some View {
    Button {
      isEditing = true
    } label: {
      Label(title: { Text("Add Tag", tableName: "Workspace") }, icon: { Image(systemName: "plus") })
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textTertiary)
        .frame(minHeight: Self.lineHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(LibraryAccessibilityID.tagsAdd)
  }

  private var field: some View {
    TextField(text: $model.raw) { Text("Find or create a tag", tableName: "Workspace") }
      .labelsHidden()
      .textFieldStyle(.plain)
      .shadowFont(.body)
      .foregroundStyle(ShadowColor.textPrimary)
      .focused($isFocused)
      .onAppear { isFocused = true }
      .autocorrectionDisabled()
      #if os(iOS)
        .textInputAutocapitalization(.never)
      #endif
      .submitLabel(.done)
      .onSubmit {
        model.submit()
        // Return leaves the field on iOS, but one tag is often followed by another.
        isFocused = true
      }
      .onKeyPress(.downArrow) { model.moveHighlight(by: 1) ? .handled : .ignored }
      .onKeyPress(.upArrow) { model.moveHighlight(by: -1) ? .handled : .ignored }
      .onKeyPress(.escape) {
        guard !isAlwaysEditing || !model.text.isEmpty else { return .ignored }
        if isAlwaysEditing { model.clear() } else { isFocused = false }
        return .handled
      }
      .overlay(alignment: .leading) {
        if model.text.isEmpty {
          Text("Find or create a tag", tableName: "Workspace")
            .shadowFont(.body)
            .foregroundStyle(ShadowColor.textPlaceholder)
            .lineLimit(1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
      .frame(minWidth: Self.fieldWidth, minHeight: Self.lineHeight, alignment: .leading)
      .accessibilityIdentifier(LibraryAccessibilityID.tagsField)
  }

  @ViewBuilder
  private var suggestions: some View {
    let suggestions = model.suggestions
    let chosen = model.highlighted ?? suggestions.best
    if !suggestions.rows.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(suggestions.rows.enumerated()), id: \.element.id) { index, row in
          Button {
            model.take(row)
            isFocused = true
          } label: {
            suggestion(row)
              .padding(.horizontal, Spacing.space2)
              .frame(maxWidth: .infinity, minHeight: ShadowDensity.current == .touch ? ShadowMetrics.rowTouch : ShadowMetrics.controlMacMd, alignment: .leading)
              .background(index == chosen ? ShadowColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(index == chosen ? .isSelected : [])
          .accessibilityIdentifier(LibraryAccessibilityID.tagSuggestion(row))
        }
      }
      .padding(Spacing.space1)
      .frame(maxWidth: Self.suggestionsWidth)
      .background(ShadowColor.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.borderDefault) }
    }
  }

  @ViewBuilder
  private func suggestion(_ row: TagSuggestions.Row) -> some View {
    switch row {
    case .tag(let tag): ColorChip(title: tag.name, color: tag.color)
    case .create(let name):
      Label(title: { Text("Create “\(name)”", tableName: "Workspace") }, icon: { Image(systemName: "plus") }).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
    }
  }

  private static var lineHeight: CGFloat { ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac }
  private static let fieldWidth: CGFloat = 160
  private static let suggestionsWidth: CGFloat = 320
}
