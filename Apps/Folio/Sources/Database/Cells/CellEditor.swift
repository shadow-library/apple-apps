import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Edits one field of one or more rows in place, in a popover or in a sheet, whichever the type and the width need. `typed` is what the owner typed to start it, which
/// replaces the text of the cell.
struct CellEditor: View {
  let rows: [PageID]
  let field: DatabaseField
  let value: ComputedValue
  let lookup: DatabaseLookup
  let changes: RowChanges
  var typed: String?
  let onExit: (CellExit) -> Void

  var body: some View {
    let cell = EditedCell(rows: rows, field: field, value: value, lookup: lookup, changes: changes, typed: typed, exit: onExit)
    Group {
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
    .frame(maxWidth: .infinity, alignment: .leading)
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
  let exit: (CellExit) -> Void

  var title: Text { Text(verbatim: DatabaseWords.name(of: field)) }

  func apply(_ work: @escaping @MainActor (DatabaseWrites) async throws -> RowPatch) {
    changes.apply(LocalizedStringResource("Edit Value", table: "Database"), work)
  }
}
