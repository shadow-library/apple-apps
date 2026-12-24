import FolioCore
import Foundation

/// The commands of a table, its rows and its columns, among them everything the pointer does by pulling.
@MainActor
struct TableMenu {
  let context: BlockContext
  let table: BlockID

  private func item(
    _ key: String, _ title: String, _ systemImage: String? = nil, isOn: Bool? = nil, isDestructive: Bool = false, isEnabled: Bool = true,
    _ change: @escaping (inout EditorState) -> EditorSelection?
  ) -> BlockMenuItem {
    BlockMenuItem("table-\(key)", title, systemImage: systemImage, isOn: isOn, isDestructive: isDestructive, isEnabled: isEnabled) { [context] in
      context.model.activate(context.view)
      context.model.perform(change)
    }
  }

  /// For the menu of the block itself.
  var whole: [BlockMenuItem] {
    let table = table
    return [
      item("add-row", String(localized: "Add Row", table: "Blocks"), "rectangle.split.1x2") { $0.addRow(to: table) },
      item("add-column", String(localized: "Add Column", table: "Blocks"), "rectangle.split.2x1") { $0.addColumn(to: table) }, headerRow, headerColumn,
    ]
  }

  private var attributes: BlockAttributes { context.tree[table]?.attributes ?? BlockAttributes() }

  private var headerRow: BlockMenuItem {
    let (table, isOn) = (table, attributes.hasHeaderRow)
    return item("header-row", String(localized: "Header Row", table: "Blocks"), isOn: isOn) { $0.setHeader(row: !isOn, of: table) }
  }

  private var headerColumn: BlockMenuItem {
    let (table, isOn) = (table, attributes.hasHeaderColumn)
    return item("header-column", String(localized: "Header Column", table: "Blocks"), isOn: isOn) { $0.setHeader(column: !isOn, of: table) }
  }

  func row(_ index: Int, of grid: TableGrid) -> [BlockMenuSection] {
    guard grid.rows.indices.contains(index) else { return [] }
    let (table, row, last) = (table, grid.rows[index], grid.rows.count - 1)
    return [
      BlockMenuSection(
        id: "insert",
        items: [
          item("insert-above", String(localized: "Insert Row Above", table: "Blocks"), "arrow.up.to.line") { $0.addRow(to: table, at: index) },
          item("insert-below", String(localized: "Insert Row Below", table: "Blocks"), "arrow.down.to.line") { $0.addRow(to: table, at: index + 1) },
        ]),
      BlockMenuSection(
        id: "move",
        items: [
          item("row-up", String(localized: "Move Row Up", table: "Blocks"), "arrow.up", isEnabled: index > 0) { $0.moveRow(row, to: index - 1) },
          item("row-down", String(localized: "Move Row Down", table: "Blocks"), "arrow.down", isEnabled: index < last) { $0.moveRow(row, to: index + 1) },
        ]), BlockMenuSection(id: "header", items: index == 0 ? [headerRow] : []),
      BlockMenuSection(id: "delete", items: [item("row-delete", String(localized: "Delete Row", table: "Blocks"), "trash", isDestructive: true) { $0.removeRow(row) }]),
    ]
  }

  func column(_ index: Int, of grid: TableGrid) -> [BlockMenuSection] {
    guard grid.columns.indices.contains(index) else { return [] }
    let (table, column, last) = (table, grid.columns[index], grid.columns.count - 1)
    let width = CGFloat(column.width ?? Int(TableWidths.comfortable))
    return [
      BlockMenuSection(
        id: "insert",
        items: [
          item("insert-before", String(localized: "Insert Column Before", table: "Blocks"), "arrow.left.to.line") { $0.addColumn(to: table, at: index) },
          item("insert-after", String(localized: "Insert Column After", table: "Blocks"), "arrow.right.to.line") { $0.addColumn(to: table, at: index + 1) },
        ]),
      BlockMenuSection(
        id: "move",
        items: [
          item("column-before", String(localized: "Move Column Before", table: "Blocks"), "arrow.left", isEnabled: index > 0) {
            $0.moveColumn(column.id, of: table, to: index - 1)
          },
          item("column-after", String(localized: "Move Column After", table: "Blocks"), "arrow.right", isEnabled: index < last) {
            $0.moveColumn(column.id, of: table, to: index + 1)
          },
        ]),
      BlockMenuSection(
        id: "width",
        items: [
          item("wider", String(localized: "Wider", table: "Blocks"), "arrow.left.and.right") { $0.setWidth(TableWidths.resized(width, by: 40), ofColumn: column.id, of: table) },
          item("narrower", String(localized: "Narrower", table: "Blocks"), "arrow.right.and.line.vertical.and.arrow.left") {
            $0.setWidth(TableWidths.resized(width, by: -40), ofColumn: column.id, of: table)
          },
          item("width-reset", String(localized: "Automatic Width", table: "Blocks"), isEnabled: column.width != nil) { $0.setWidth(nil, ofColumn: column.id, of: table) },
        ]), BlockMenuSection(id: "header", items: index == 0 ? [headerColumn] : []),
      BlockMenuSection(
        id: "delete", items: [item("column-delete", String(localized: "Delete Column", table: "Blocks"), "trash", isDestructive: true) { $0.removeColumn(column.id, of: table) }]),
    ]
  }
}

/// The commands of blocks side by side.
@MainActor
struct ColumnMenu {
  let context: BlockContext
  let row: BlockID

  private func item(
    _ key: String, _ title: String, _ systemImage: String, isDestructive: Bool = false, isEnabled: Bool = true, _ change: @escaping (inout EditorState) -> EditorSelection?
  ) -> BlockMenuItem {
    BlockMenuItem("columns-\(key)", title, systemImage: systemImage, isDestructive: isDestructive, isEnabled: isEnabled) { [context] in
      context.model.activate(context.view)
      context.model.perform(change)
    }
  }

  var whole: [BlockMenuItem] {
    let (row, columns) = (row, context.tree.columns(of: row))
    let shares = Set(ColumnShares.shares(of: row, in: context.tree))
    return [
      item("add", String(localized: "Add Column", table: "Blocks"), "rectangle.split.2x1", isEnabled: columns.count < EditorState.maximumColumns) { $0.addColumn(toRow: row) },
      item("equal", String(localized: "Make Columns Equal", table: "Blocks"), "equal", isEnabled: shares.count > 1) {
        $0.updateAttributes(of: columns) { $0.columnPermille = nil }
      },
    ]
  }

  func sections(for column: BlockID) -> [BlockMenuSection] {
    let (row, columns) = (row, context.tree.columns(of: row))
    guard let index = columns.firstIndex(of: column) else { return [] }
    // The last column has no edge after it, so it grows by the one before.
    let isLast = index == columns.count - 1
    let edge = isLast ? columns[max(index - 1, 0)] : column
    let step = isLast ? -50 : 50
    return [
      BlockMenuSection(
        id: "insert",
        items: [
          item("before", String(localized: "Insert Column Before", table: "Blocks"), "arrow.left.to.line") { $0.addColumn(toRow: row, at: index) },
          item("after", String(localized: "Insert Column After", table: "Blocks"), "arrow.right.to.line") { $0.addColumn(toRow: row, at: index + 1) },
        ]),
      BlockMenuSection(
        id: "width",
        items: [
          item("wider", String(localized: "Wider", table: "Blocks"), "arrow.left.and.right") { $0.moveDivider(after: edge, by: step) },
          item("narrower", String(localized: "Narrower", table: "Blocks"), "arrow.right.and.line.vertical.and.arrow.left") { $0.moveDivider(after: edge, by: -step) },
        ] + whole.dropFirst()),
      BlockMenuSection(
        id: "delete",
        items: [
          item("dissolve", String(localized: "Remove Column", table: "Blocks"), "rectangle.badge.minus") { $0.removeColumn(column) },
          item("delete", String(localized: "Delete Column", table: "Blocks"), "trash", isDestructive: true) { $0.delete([column]) },
        ]),
    ]
  }
}
