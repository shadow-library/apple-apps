import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// Types into the cell itself. Longer words get a panel of their own, which Return leaves room for new lines in.
struct TextCellEditor: View {
  let cell: EditedCell
  let input: CellEditorKind.TextInput
  @State private var text: String
  @State private var isExpanded: Bool
  @State private var isPanelShown = false
  @State private var hasLeft = false
  @State private var isWrong = false
  @FocusState private var isFocused: Bool

  private let original: String

  /// What a Mac calls Tab with Shift held.
  private static let backTab = KeyEquivalent("\u{19}")

  init(cell: EditedCell, input: CellEditorKind.TextInput) {
    self.cell = cell
    self.input = input
    original = CellTyping.text(of: cell.value, as: input, locale: .autoupdatingCurrent)
    let first = cell.typed ?? original
    _text = State(initialValue: first)
    _isExpanded = State(initialValue: input == .words && CellTyping.needsRoom(first))
  }

  var body: some View {
    Group {
      if isExpanded {
        CellView(value: text.isEmpty ? .empty : .text(text), field: cell.field, lookup: cell.lookup)
          .onAppear { isPanelShown = true }
          .databasePopover(
            isPresented: Binding(get: { isPanelShown && !hasLeft }, set: { if !$0 { leave(.done) } }), title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellTextDone
          ) {
            LongTextEditor(text: $text, cancel: { leave(.cancelled) }, done: { leave(.done) })
          }
      } else {
        line
      }
    }
    .onDisappear(perform: keep)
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
    .onChange(of: text) { isWrong = false }
    .onChange(of: isFocused) { was, focused in
      if was, !focused, !isExpanded { leave(.done) }
    }
  }

  @ViewBuilder
  private var field: some View {
    let field = TextField(text: $text) { cell.title }.lineLimit(1)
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
      cell.changes.window.say(LocalizedStringResource("Enter a number.", table: "Database"), systemImage: "exclamationmark.triangle", intent: .warning)
      return
    }
    leave(exit)
  }

  private var fits: Bool { CellTyping.fits(text, as: input, locale: .autoupdatingCurrent) }

  private func leave(_ exit: CellExit) {
    guard !hasLeft else { return }
    if exit == .cancelled { hasLeft = true } else { keep() }
    cell.exit(exit)
  }

  /// Also runs when the cell scrolls away or another one is edited, which has already moved on and must not hear of it.
  private func keep() {
    guard !hasLeft else { return }
    hasLeft = true
    if fits, text != original { save() }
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
