import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The menu of a cell: what can be done with what is selected, then what can be done with its row.
struct GridCellMenu: View {
  let place: CellPlace
  let model: DatabaseModel
  let state: GridState

  var body: some View {
    let edits = GridEdits(model, state)
    let field = model.snapshot?.field(place.field)
    if let field, field.isEditable, field.key != .title { editing(field) }
    Button {
      act { edits.copy() }
    } label: {
      Label(title: { Text("Copy Cells", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "doc.on.doc") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableMenuCopy)
    Button {
      act { edits.paste() }
    } label: {
      Label(title: { Text("Paste", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "doc.on.clipboard") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableMenuPaste)
    if field?.isEditable == true {
      Button {
        act { edits.clear() }
      } label: {
        Label(title: { Text("Clear Cells", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "eraser") })
      }
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableMenuClear)
    }
    if !model.isLocked {
      Button {
        if let condition = edits.condition(place) { LayoutActions(model).filter(condition) }
      } label: {
        Label(title: { Text("Filter by This Value", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "line.3.horizontal.decrease") })
      }
      .disabled(edits.condition(place) == nil)
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableMenuFilter)
    }
    Divider()
    LayoutRowMenu(row: place.row, group: place.group, model: model, insertsBeside: true)
  }

  @ViewBuilder
  private func editing(_ field: DatabaseField) -> some View {
    let rows = editedRows
    Button {
      state.edit(place, model, rows: rows)
    } label: {
      if rows.count > 1 {
        Label(title: { Text("Edit in \(rows.count) Rows", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "pencil") })
      } else {
        Label(title: { Text("Edit \(LayoutWords.name(of: field))", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "pencil") })
      }
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableMenuEdit)
  }

  /// Several rows are edited at once when they are selected, as rows or as cells of this column.
  private var editedRows: [PageID] {
    if let snapshot = model.snapshot, model.selection.count > 1, model.selection.contains(place.row) { return LayoutActions(model).affected(by: place.row, snapshot) }
    if let block = state.block, block.columns.count == 1, isSelected { return state.map.rows(in: block) }
    return [place.row]
  }

  private var isSelected: Bool {
    guard let block = state.block, let position = state.map.position(of: place) else { return false }
    return block.rows.contains(position.row) && block.columns.contains(position.column)
  }

  /// A menu opened on a cell outside the selection is about that cell.
  private func act(_ work: () -> Void) {
    if !isSelected { state.select(place) }
    work()
  }
}

/// Everything the heading of a column can do: how its property is set up, and what the view does with it.
struct GridColumnMenu: View {
  let field: DatabaseField
  let model: DatabaseModel
  let state: GridState

  private var actions: LayoutActions { LayoutActions(model) }

  var body: some View {
    Group {
      if case .property(let property) = field.key {
        item(LocalizedStringResource("Edit Property…", table: "DatabaseLayouts"), "slider.horizontal.3", DatabaseLayoutsAccessibilityID.tableColumnEdit) {
          state.editedProperty = property
        }
        Divider()
      }
      sorting
      GridFilterMenu(field: field, model: model)
      grouping
      calculating
      Divider()
      item(LocalizedStringResource("Insert Left", table: "DatabaseLayouts"), "arrow.left.to.line", DatabaseLayoutsAccessibilityID.tableColumnInsertLeft) { insert(.before) }
      item(LocalizedStringResource("Insert Right", table: "DatabaseLayouts"), "arrow.right.to.line", DatabaseLayoutsAccessibilityID.tableColumnInsertRight) { insert(.after) }
      item(LocalizedStringResource("Move Left", table: "DatabaseLayouts"), "arrow.left", DatabaseLayoutsAccessibilityID.tableColumnMoveLeft) { move(-1) }.disabled(
        neighbor(-1) == nil)
      item(LocalizedStringResource("Move Right", table: "DatabaseLayouts"), "arrow.right", DatabaseLayoutsAccessibilityID.tableColumnMoveRight) { move(1) }.disabled(
        neighbor(1) == nil)
      widening
      ShadowMenuChoice(isSelected: model.view?.options.wrapsCells == true, identifier: DatabaseLayoutsAccessibilityID.tableColumnWrap) {
        actions.editOptions { $0.wrapsCells.toggle() }
      } title: {
        Text("Wrap Cells", tableName: "DatabaseLayouts")
      }
      if field.key != .title {
        Divider()
        item(LocalizedStringResource("Hide Property", table: "DatabaseLayouts"), "eye.slash", DatabaseLayoutsAccessibilityID.tableColumnHide) { actions.hide(field.key) }
      }
    }
    .disabled(model.isLocked)
  }

  private func item(_ title: LocalizedStringResource, _ symbol: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title: { Text(title) }, icon: { Image(systemName: symbol) }) }.accessibilityIdentifier(identifier)
  }

  @ViewBuilder
  private var sorting: some View {
    let sort = model.view?.sorts.first { $0.field == field.key }
    ShadowMenuChoice(isSelected: sort?.isAscending == true, identifier: DatabaseLayoutsAccessibilityID.tableColumnSortUp) {
      actions.sort(by: field.key, ascending: true)
    } title: {
      Text("Sort Ascending", tableName: "DatabaseLayouts")
    }
    ShadowMenuChoice(isSelected: sort?.isAscending == false, identifier: DatabaseLayoutsAccessibilityID.tableColumnSortDown) {
      actions.sort(by: field.key, ascending: false)
    } title: {
      Text("Sort Descending", tableName: "DatabaseLayouts")
    }
    if sort != nil {
      item(LocalizedStringResource("Remove Sort", table: "DatabaseLayouts"), "xmark", DatabaseLayoutsAccessibilityID.tableColumnSortRemove) { actions.removeSort(by: field.key) }
    }
  }

  @ViewBuilder
  private var grouping: some View {
    if model.snapshot?.grouping?.field == field.key {
      item(LocalizedStringResource("Stop Grouping", table: "DatabaseLayouts"), "rectangle.stack.badge.minus", DatabaseLayoutsAccessibilityID.tableColumnUngroup) {
        actions.group(by: nil)
      }
    } else if field.isGroupable {
      item(LocalizedStringResource("Group by This Property", table: "DatabaseLayouts"), "rectangle.stack", DatabaseLayoutsAccessibilityID.tableColumnGroup) {
        actions.group(by: field.key)
      }
    }
  }

  private var calculating: some View {
    Menu {
      GridCalculationChoices(field: field, model: model)
    } label: {
      Label(title: { Text("Calculate", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "sum") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableColumnCalculate)
  }

  private var widening: some View {
    Menu {
      item(LocalizedStringResource("Wider", table: "DatabaseLayouts"), "arrow.left.and.right", DatabaseLayoutsAccessibilityID.tableColumnWider) { widen(by: Self.widthStep) }
        .disabled(field.width >= ViewDefaults.widths.upperBound)
      item(LocalizedStringResource("Narrower", table: "DatabaseLayouts"), "arrow.right.and.line.vertical.and.arrow.left", DatabaseLayoutsAccessibilityID.tableColumnNarrower) {
        widen(by: -Self.widthStep)
      }
      .disabled(field.width <= ViewDefaults.widths.lowerBound)
      item(LocalizedStringResource("Reset Width", table: "DatabaseLayouts"), "arrow.uturn.backward", DatabaseLayoutsAccessibilityID.tableColumnResetWidth) {
        actions.setWidth(nil, of: field.key)
      }
      .disabled(field.width == ViewDefaults.width(of: field.form))
    } label: {
      Label(title: { Text("Column Width", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "arrow.left.and.right") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableColumnWidth)
  }

  private func widen(by step: Int) { actions.setWidth(min(max(field.width + step, ViewDefaults.widths.lowerBound), ViewDefaults.widths.upperBound), of: field.key) }

  private func insert(_ side: LayoutActions.Side) {
    actions.insertProperty(side, field.key) { property in state.editedProperty = property }
  }

  private func neighbor(_ step: Int) -> ListSpot<FieldKey>? {
    let columns = model.snapshot?.columns.map(\.key) ?? []
    guard let index = columns.firstIndex(of: field.key), columns.indices.contains(index + step) else { return nil }
    return step < 0 ? .before(columns[index + step]) : .after(columns[index + step])
  }

  private func move(_ step: Int) { if let spot = neighbor(step) { actions.moveColumn(field.key, to: spot) } }

  private static let widthStep = 40
}

/// Conditions that need nothing typed, one click each. The rest are made in the filters of the view.
struct GridFilterMenu: View {
  let field: DatabaseField
  let model: DatabaseModel

  var body: some View {
    let offered = FilterOperator.offered(for: field)
    Menu {
      if case .property(let property) = field.key, let options = model.snapshot?.lookup.options(of: property), !options.isEmpty {
        let comparison = offered.contains(.equals) ? FilterOperator.equals : .contains
        ForEach(options, id: \.id) { option in
          button(FilterCondition(field.key, comparison, .options([option.id])), DatabaseLayoutsAccessibilityID.tableFilterOption(option.id)) { Text(verbatim: option.name) }
        }
        Divider()
      }
      if field.shape == .flag {
        button(FilterCondition(field.key, .equals, .flag(true)), DatabaseLayoutsAccessibilityID.tableFilterChecked) { Text("Checked", tableName: "DatabaseLayouts") }
        button(FilterCondition(field.key, .equals, .flag(false)), DatabaseLayoutsAccessibilityID.tableFilterUnchecked) { Text("Unchecked", tableName: "DatabaseLayouts") }
      }
      if offered.contains(.isEmpty) {
        button(FilterCondition(field.key, .isEmpty), DatabaseLayoutsAccessibilityID.tableFilterEmpty) { Text("Is Empty", tableName: "DatabaseLayouts") }
      }
      if offered.contains(.isNotEmpty) {
        button(FilterCondition(field.key, .isNotEmpty), DatabaseLayoutsAccessibilityID.tableFilterNotEmpty) { Text("Is Not Empty", tableName: "DatabaseLayouts") }
      }
    } label: {
      Label(title: { Text("Filter", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "line.3.horizontal.decrease") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableColumnFilter)
  }

  private func button(_ condition: FilterCondition, _ identifier: String, @ViewBuilder _ title: () -> Text) -> some View {
    let title = title()
    return Button {
      LayoutActions(model).filter(condition)
    } label: {
      title
    }
    .accessibilityIdentifier(identifier)
  }
}

struct GridCalculationChoices: View {
  let field: DatabaseField
  let model: DatabaseModel

  var body: some View {
    let options = model.view?.options
    let current = options?.calculations[field.key]
    let isNewer = options?.hasUnknownCalculation(of: field.key) == true
    if isNewer { NewerMenuChoice() }
    ShadowMenuChoice(isSelected: current == nil && !isNewer, identifier: DatabaseLayoutsAccessibilityID.tableCalculation("none")) {
      LayoutActions(model).calculate(nil, of: field.key)
    } title: {
      Text("None", tableName: "DatabaseLayouts")
    }
    ForEach(RollupFunction.offered(for: field.shape), id: \.self) { function in
      ShadowMenuChoice(isSelected: current == function, identifier: DatabaseLayoutsAccessibilityID.tableCalculation(function.rawValue)) {
        LayoutActions(model).calculate(function, of: field.key)
      } title: {
        Text(LayoutWords.calculation(function))
      }
    }
  }
}
