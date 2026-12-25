import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// Types into the cell itself. Longer words get a panel of their own, which Return leaves room for new lines in.
struct TextCellEditor: View {
  let cell: EditedCell
  let input: CellEditorKind.TextInput
  @State private var draft: EditDraft<String>
  @State private var isExpanded: Bool
  @State private var isPanelShown = false
  @State private var hasLeft = false
  @State private var isWrong = false
  @FocusState private var isFocused: Bool

  /// What a Mac calls Tab with Shift held.
  private static let backTab = KeyEquivalent("\u{19}")

  init(cell: EditedCell, input: CellEditorKind.TextInput) {
    self.cell = cell
    self.input = input
    let draft = EditDraft(CellTyping.text(of: cell.value, as: input, locale: .autoupdatingCurrent), typed: cell.typed)
    _draft = State(initialValue: draft)
    _isExpanded = State(initialValue: input == .words && CellTyping.needsRoom(draft.value))
  }

  var body: some View {
    Group {
      if isExpanded {
        CellView(value: text.isEmpty ? .empty : .text(text), field: cell.field, lookup: cell.lookup)
          .onAppear { isPanelShown = true }
          .databasePopover(
            isPresented: Binding(get: { isPanelShown && !hasLeft }, set: { if !$0 { leave(.done) } }), title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellTextDone
          ) {
            LongTextEditor(text: $draft.value, cancel: { leave(.cancelled) }, done: { leave(.done, asEntered: true) })
          }
      } else {
        line
      }
    }
    .onChange(of: cell.value) { _, value in draft.follow(CellTyping.text(of: value, as: input, locale: .autoupdatingCurrent)) }
    .onDisappear { keep() }
    .savesBeforeStopping {
      guard !hasLeft, draft.isChanged, fits else { return }
      save()
      draft = EditDraft(text)
    }
  }

  private var line: some View {
    HStack(spacing: Spacing.space1) {
      field
        .textFieldStyle(.plain)
        .shadowFont(.body)
        .foregroundStyle(isWrong ? ShadowColor.dangerText : ShadowColor.textPrimary)
        .focused($isFocused)
        .focusEffectDisabled()
        .onSubmit { submit(.done) }
        .onKeyPress(keys: [.tab, Self.backTab], phases: .down) { press in
          submit(press.modifiers.contains(.shift) || press.key == Self.backTab ? .previous : .next)
          return .handled
        }
        #if os(macOS)
          .onExitCommand { leave(.cancelled) }
        #else
          .onKeyPress(.escape) {
            leave(.cancelled)
            return .handled
          }
        #endif
        .accessibilityLabel(cell.title)
        .accessibilityIdentifier(DatabaseAccessibilityID.cellText)
      if input == .words {
        IconButton(title: Text("More Room", tableName: "Database"), systemImage: "arrow.up.left.and.arrow.down.right", identifier: DatabaseAccessibilityID.cellExpand) {
          isExpanded = true
        }
        .foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .onAppear { isFocused = true }
    .onChange(of: draft) { isWrong = false }
    .onChange(of: isFocused) { was, focused in
      if was, !focused, !isExpanded { leave(.done) }
    }
  }

  @ViewBuilder
  private var field: some View {
    let field = TextField(text: $draft.value) { cell.title }.lineLimit(1)
    #if os(iOS)
      switch input {
      case .title, .words: field
      case .number: field.keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
      case .url: field.keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
      case .email: field.keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
      case .phone: field.keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
      }
    #else
      field.autocorrectionDisabled(input != .title && input != .words)
    #endif
  }

  /// Return and Tab keep the owner in the cell while what it says does not fit; leaving it another way drops that.
  private func submit(_ exit: CellExit) {
    guard fits else {
      isWrong = true
      warn(request)
      return
    }
    leave(exit, asEntered: true)
  }

  private var text: String { draft.value }
  private var fits: Bool { CellTyping.fits(text, as: input, locale: .autoupdatingCurrent) }

  private var request: LocalizedStringResource {
    switch input {
    case .title, .words, .number: LocalizedStringResource("Enter a number.", table: "Database")
    case .url: LocalizedStringResource("Enter a web address.", table: "Database")
    case .email: LocalizedStringResource("Enter an email address.", table: "Database")
    case .phone: LocalizedStringResource("Enter a phone number.", table: "Database")
    }
  }

  private func warn(_ message: LocalizedStringResource) { cell.changes.window.say(message, systemImage: "exclamationmark.triangle", intent: .warning) }

  private func leave(_ exit: CellExit, asEntered isEntered: Bool = false) {
    guard !hasLeft else { return }
    if exit == .cancelled { hasLeft = true } else { keep(asEntered: isEntered) }
    cell.exit(exit)
  }

  /// Also runs when the cell scrolls away or another one is edited, which has already moved on and must not hear of it. Several rows may differ from what the editor
  /// started with, so for them Return writes that too.
  private func keep(asEntered isEntered: Bool = false) {
    guard !hasLeft else { return }
    hasLeft = true
    guard draft.isChanged || (isEntered && cell.rows.count > 1) else { return }
    if fits { save() } else { warn(LocalizedStringResource("The value doesn’t fit this property.", table: "Database")) }
  }

  private func save() {
    let (rows, key, text) = (cell.rows, cell.field.key, text)
    guard input == .words, rows.count == 1, let row = rows.first, case .property(let property) = key else {
      cell.apply { writes in try await writes.setText(text, of: key, in: rows, locale: .autoupdatingCurrent) }
      return
    }
    let workspace = cell.changes.workspace
    cell.apply { writes in
      guard case .text(let styled)? = try await workspace.read({ try $0.cells(of: row)[property] }) else {
        return try await writes.setText(text, of: key, in: rows, locale: .autoupdatingCurrent)
      }
      return try await writes.set(text.isEmpty ? nil : .text(CellTyping.edited(styled, to: text)), of: key, in: rows)
    }
  }
}

private struct LongTextEditor: View {
  @Binding var text: String
  let cancel: () -> Void
  let done: () -> Void
  @FocusState private var isFocused: Bool
  @Environment(\.isInDatabasePopover) private var isInPopover

  var body: some View {
    TextEditor(text: $text)
      .shadowFont(.body)
      .scrollContentBackground(.hidden)
      .focused($isFocused)
      .padding(Spacing.space3)
      .frame(minHeight: isInPopover ? 180 : nil, maxHeight: isInPopover ? 320 : .infinity)
      .onKeyPress(keys: [.return], phases: .down) { press in
        guard press.modifiers.contains(.command) else { return .ignored }
        done()
        return .handled
      }
      #if os(macOS)
        .onExitCommand(perform: cancel)
      #endif
      .onAppear { isFocused = true }
      .accessibilityIdentifier(DatabaseAccessibilityID.cellLongText)
  }
}
