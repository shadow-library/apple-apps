import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Edits one field of one or more rows in place, in a popover or in a sheet, whichever the type and the width need. `typed` is what the owner typed to start it, which
/// replaces the text of the cell. A value only a newer version can read is taken for empty, so the owner is asked before anything takes its place.
struct CellEditor: View {
  let rows: [PageID]
  let field: DatabaseField
  let value: ComputedValue
  let lookup: DatabaseLookup
  let changes: RowChanges
  var typed: String?
  let onExit: (CellExit) -> Void
  @State private var isReplacing = false
  @State private var turn: PageSteps.Turn?

  var body: some View {
    Group {
      if value == .unsupported, !isReplacing {
        CellView(value: value, field: field, lookup: lookup).modifier(NewerValueQuestion(isReplacing: $isReplacing) { onExit(.cancelled) })
      } else {
        editor(value == .unsupported ? .empty : value)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear { turn = changes.window.steps.turn }
  }

  private func editor(_ value: ComputedValue) -> some View {
    let cell = EditedCell(rows: rows, field: field, value: value, lookup: lookup, changes: changes, typed: typed, turn: turn, exit: onExit)
    return Group {
      switch CellEditorKind(field) {
      case .text(let input): TextCellEditor(cell: cell, input: input)
      case .options(let property, let many): OptionCellEditor(cell: cell, property: property, allowsSeveral: many)
      case .date: DateCellEditor(cell: cell)
      case .check: CheckCellEditor(cell: cell)
      case .files(let property): FilesCellEditor(cell: cell, property: property)
      case .relation(let property): RelationCellEditor(cell: cell, property: property)
      case .tags: TagsCellEditor(cell: cell)
      case .none: CellView(value: value, field: field, lookup: lookup).onAppear { onExit(.cancelled) }
      }
    }
  }
}

private struct NewerValueQuestion: ViewModifier {
  @Binding var isReplacing: Bool
  let onCancel: () -> Void
  @State private var isAsking = false

  func body(content: Content) -> some View {
    content
      .shadowConfirmationDialog(Text("Replace this value?", tableName: "Database"), isPresented: $isAsking, titleVisibility: .visible) {
        Button(role: .destructive) {
          isReplacing = true
        } label: {
          Text("Replace Value", tableName: "Database")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(DatabaseAccessibilityID.cellReplace)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Database")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(DatabaseAccessibilityID.cellReplaceCancel)
      } message: {
        Text(NewerVersion.note)
      }
      .onAppear { isAsking = true }
      .onChange(of: isAsking) { _, asking in
        guard !asking else { return }
        // The button may be told only after the dialog has gone.
        Task { if !isReplacing { onCancel() } }
      }
  }
}

/// What every editor of a value works on.
struct EditedCell {
  let rows: [PageID]
  let field: DatabaseField
  let value: ComputedValue
  let lookup: DatabaseLookup
  let changes: RowChanges
  let typed: String?
  /// The page the editor was opened on, which can have gone when the editor hears that it has.
  let turn: PageSteps.Turn?
  let exit: (CellExit) -> Void

  var title: Text { Text(verbatim: DatabaseWords.name(of: field)) }

  func apply(_ work: @escaping @MainActor (DatabaseWrites) async throws -> RowPatch) {
    changes.apply(LocalizedStringResource("Edit Value", table: "Database"), since: turn, work)
  }
}
