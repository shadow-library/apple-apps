import FolioCore
import SwiftUI

struct DatabaseView: View {
  let database: PageID
  let style: DatabaseStyle

  var body: some View { EmptyView() }
}

/// The properties of a row, on the row's own page.
struct RowPropertiesPanel: View {
  let row: PageID

  var body: some View { EmptyView() }
}

/// A value to look at. It takes no input of its own except for links in a panel.
struct CellView: View {
  let value: ComputedValue
  let field: DatabaseField
  let lookup: DatabaseLookup
  var style = CellStyle.table(wraps: false)

  var body: some View { EmptyView() }
}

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

  var body: some View { EmptyView() }
}

/// The settings of one property, for a column's menu.
struct PropertyEditor: View {
  let property: PropertyID
  let model: DatabaseModel

  var body: some View { EmptyView() }
}

/// What can be done with rows: open, copy, duplicate, move, delete. The same in every layout's context menu.
struct RowActionsMenu: View {
  let rows: [PageID]
  let model: DatabaseModel

  var body: some View { EmptyView() }
}
