import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A line of a panel that leads on to another page, with what is chosen there.
struct PanelLink: View {
  let title: Text
  var value: Text?
  var symbol: String?
  let identifier: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: Spacing.space2) {
        if let symbol { Image(systemName: symbol).foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space5) }
        title.foregroundStyle(ShadowColor.textPrimary)
        Spacer(minLength: Spacing.space2)
        if let value { value.foregroundStyle(ShadowColor.textSecondary).lineLimit(1) }
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier)
  }
}

/// A line of a panel that does something at once.
struct PanelAction: View {
  let title: Text
  let symbol: String
  let identifier: String
  var role: ButtonRole?
  let action: () -> Void

  var body: some View {
    Button(role: role, action: action) {
      HStack(spacing: Spacing.space2) {
        Image(systemName: symbol).frame(width: Spacing.space5)
        title
        Spacer(minLength: 0)
      }
      .foregroundStyle(role == .destructive ? ShadowColor.destructiveLabel : ShadowColor.accentText)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier)
  }
}

/// A name that is saved on Return and when the field is left, and goes back to what it was when it is emptied or taken.
struct PanelNameField: View {
  let title: Text
  let name: String
  let identifier: String
  var allowsEmpty = false
  let rename: (String) -> Void
  @State private var draft: EditDraft<String>
  /// What was asked for last, so that a name that is refused is asked for once and not again with every way out of the field.
  @State private var asked: String?
  @FocusState private var isFocused: Bool

  init(title: Text, name: String, identifier: String, allowsEmpty: Bool = false, rename: @escaping (String) -> Void) {
    self.title = title
    self.name = name
    self.identifier = identifier
    self.allowsEmpty = allowsEmpty
    self.rename = rename
    _draft = State(initialValue: EditDraft(name))
  }

  var body: some View {
    TextField(text: $draft.value, prompt: title.shadowPrompt()) { title }
      .textFieldStyle(.plain)
      .focused($isFocused)
      .submitLabel(.done)
      .onSubmit(save)
      .onChange(of: isFocused) { if !isFocused { save() } }
      .onChange(of: name) {
        asked = nil
        if isFocused { draft.follow(name) } else { draft = EditDraft(name) }
      }
      .task(id: isFocused) {
        guard !isFocused, asked != nil else { return }
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, asked != nil else { return }
        asked = nil
        draft = EditDraft(name)
      }
      .onDisappear(perform: save)
      .savesBeforeStopping(save)
      .accessibilityLabel(title)
      .accessibilityIdentifier(identifier)
  }

  private func save() {
    let new = draft.value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard draft.isChanged, new != name, allowsEmpty || !new.isEmpty else {
      draft = EditDraft(name)
      return
    }
    guard new != asked else { return }
    asked = new
    draft.value = new
    rename(new)
  }
}

/// The three dots at the end of a line.
struct DatabaseMoreLabel: View {
  let title: Text

  var body: some View {
    Label {
      title
    } icon: {
      Image(systemName: "ellipsis")
    }
    .labelStyle(.iconOnly)
    .foregroundStyle(ShadowColor.textSecondary)
    .frame(minWidth: IconButton.side, minHeight: IconButton.side)
    .contentShape(Rectangle())
  }
}

extension View {
  /// A menu that shows only its label.
  func databaseMenu() -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize() }

  /// The settings pages: grouped as the platform does, on the panel's own surface.
  func panelForm() -> some View { formStyle(.grouped).scrollContentBackground(.hidden) }

  /// A line of a list that can be reordered inside a panel.
  func panelRow() -> some View {
    listRowInsets(EdgeInsets(top: 0, leading: Spacing.space4, bottom: 0, trailing: Spacing.space2)).listRowBackground(Color.clear).listRowSeparator(.hidden)
  }
}

/// Up and down one place, for the menus beside every drag.
struct MoveMenuItems: View {
  let canMoveUp: Bool
  let canMoveDown: Bool
  let upIdentifier: String
  let downIdentifier: String
  let move: (Int) -> Void

  var body: some View {
    Button {
      move(-1)
    } label: {
      Label(title: { Text("Move Up", tableName: "Database") }, icon: { Image(systemName: "arrow.up") })
    }
    .disabled(!canMoveUp)
    .accessibilityIdentifier(upIdentifier)
    Button {
      move(1)
    } label: {
      Label(title: { Text("Move Down", tableName: "Database") }, icon: { Image(systemName: "arrow.down") })
    }
    .disabled(!canMoveDown)
    .accessibilityIdentifier(downIdentifier)
  }
}

struct PanelHeading: View {
  let title: Text

  init(_ title: Text) { self.title = title }

  var body: some View { title.shadowFont(.sectionHeader).foregroundStyle(ShadowColor.textSecondary).accessibilityAddTraits(.isHeader) }
}

struct PanelNote: View {
  let words: Text

  init(_ words: Text) { self.words = words }

  var body: some View { words.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true) }
}
