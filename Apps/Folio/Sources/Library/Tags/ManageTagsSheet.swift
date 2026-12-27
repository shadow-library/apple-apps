import FolioCore
import ShadowDesignSystem
import SwiftUI

/// All tags in one list, to add, rename, color, merge and delete them.
struct ManageTagsSheet: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View { ManageTagsList(services: services, window: window) }
}

private struct ManageTagsList: View {
  let services: FolioServices
  let window: FolioWindowModel
  @State private var toasts: ShadowToastCenter
  @State private var editing: TagEditing
  @State private var text = ""
  @FocusState private var isFocused: Bool
  @Environment(\.dismiss) private var dismiss

  init(services: FolioServices, window: FolioWindowModel) {
    self.services = services
    self.window = window
    let toasts = ShadowToastCenter()
    _toasts = State(initialValue: toasts)
    _editing = State(initialValue: TagEditing(services: services, window: window, toasts: toasts))
  }

  private var name: String { TagSuggestions.name(text) }

  var body: some View {
    let list = services.library.tags
    let shown = shown(in: list)
    List {
      Section {
        HStack(spacing: Spacing.space2) {
          TextField(text: $text) { Text("Find or create a tag", tableName: "Workspace") }
            .focused($isFocused)
            .autocorrectionDisabled()
            .onSubmit(create)
            .accessibilityIdentifier(LibraryAccessibilityID.manageTagsField)
          Button(action: create) { Text("Add", tableName: "Workspace") }
            .buttonStyle(.shadowTinted)
            .disabled(!canCreate)
            .accessibilityIdentifier(LibraryAccessibilityID.manageTagsAdd)
        }
      }
      Section {
        ForEach(shown) { item in row(item) }
        if shown.isEmpty {
          Group {
            if name.isEmpty { Text("There are no tags yet.", tableName: "Workspace") } else { Text("No tag has “\(name)” in its name.", tableName: "Workspace") }
          }
          .foregroundStyle(ShadowColor.textSecondary)
        }
      }
    }
    .shadowListStyle(.grouped)
    .frame(minHeight: LibraryMetrics.sheetListHeight)
    .tagEditing(editing)
    .shadowSheetHeader(
      Text("Manage Tags", tableName: "Workspace"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "Workspace"), systemImage: "checkmark", identifier: LibraryAccessibilityID.manageTagsDone) { dismiss() }
    )
    .shadowToastPresenter(toasts)
    .shadowSheetStyle(.form)
  }

  private var canCreate: Bool { !name.isEmpty && services.library.tags?.tag(named: name) == nil }

  private func shown(in list: TagList?) -> [TagList.Item] {
    guard let list else { return [] }
    guard !name.isEmpty else { return list.items }
    let found = Set(list.matching(name).map(\.id))
    return list.items.filter { found.contains($0.id) }
  }

  private func row(_ item: TagList.Item) -> some View {
    HStack(spacing: Spacing.space2) {
      Button {
        dismiss()
        window.navigator.open(.tag(item.tag.id))
      } label: {
        TagRowLabel(tag: item.tag, pageCount: item.pageCount)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(LibraryAccessibilityID.manageTagsRow(item.id))
      Menu {
        TagActionsMenu(tag: item.tag, editing: editing).shadowMenuContent()
      } label: {
        Label(title: { Text("More", tableName: "Workspace") }, icon: { Image(systemName: "ellipsis") })
          .labelStyle(.iconOnly)
          .frame(minWidth: IconButton.side, minHeight: IconButton.side)
          .contentShape(Rectangle())
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .fixedSize()
      .accessibilityIdentifier(LibraryAccessibilityID.manageTagsMore(item.id))
    }
    .contextMenu { TagActionsMenu(tag: item.tag, editing: editing).shadowMenuContent() }
  }

  private func create() {
    guard canCreate else { return }
    editing.create(name) {
      text = ""
      isFocused = true
    }
  }
}
