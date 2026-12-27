import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The headings of the columns, which stay at the top.
struct GridHeader: View {
  let model: DatabaseModel
  let state: GridState
  let columns: GridColumns
  let height: CGFloat
  let scale: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let window = state.window.clamped(to: 1..<max(columns.columns.count, 1))
    HStack(spacing: 0) {
      HStack(spacing: 0) {
        if columns.gutter > 0 { Color.clear.frame(width: columns.gutter, height: height) }
        if let first = columns.columns.first { heading(first) }
      }
      .background(ShadowColor.surfaceApp)
      .pinnedToLeadingEdge(direction)
      Color.clear.frame(width: columns.lead(before: window), height: 1)
      ForEach(columns.columns[window]) { heading($0) }
      if !model.isLocked, window.upperBound == columns.columns.count { addButton }
    }
    .frame(width: columns.width, height: height, alignment: .leading)
    .background(ShadowColor.surfaceApp)
    .overlay(alignment: .bottom) { ShadowColor.borderDefault.frame(height: 1) }
    .accessibilityElement(children: .contain)
  }

  private func heading(_ column: GridColumns.Column) -> some View {
    GridHeading(column: column, model: model, state: state, height: height, scale: scale).frame(width: column.width, height: height)
  }

  private var addButton: some View {
    IconButton(title: Text("Add Property", tableName: "DatabaseLayouts"), systemImage: "plus", identifier: DatabaseLayoutsAccessibilityID.tableAddProperty) {
      LayoutActions(model).insertProperty(.after, columns.columns.last?.id) { property in state.editedProperty = property }
    }
    .foregroundStyle(ShadowColor.textSecondary)
    .frame(width: columns.trailing, height: height)
  }
}

/// The heading of one column. On touch it is a menu; the pointer selects the column, drags it, and pulls its edge.
private struct GridHeading: View {
  let column: GridColumns.Column
  let model: DatabaseModel
  let state: GridState
  let height: CGFloat
  let scale: CGFloat
  @State private var isHovering = false
  @State private var startWidth: CGFloat?
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var field: DatabaseField { column.field }
  private var sort: SortRule? { model.view?.sorts.first { $0.field == field.key } }

  var body: some View {
    content
      .overlay(alignment: .trailing) { ShadowColor.borderSubtle.frame(width: 1) }
      .overlay(alignment: .trailing) { if !model.isLocked, resizes { edge } }
      .onHover { isHovering = $0 }
      .popover(isPresented: isEdited, arrowEdge: .bottom) {
        if case .property(let property) = field.key {
          PropertyEditor(property: property, model: model).frame(minWidth: 320, minHeight: 240).presentationCompactAdaptation(.sheet)
        }
      }
  }

  private var isEdited: Binding<Bool> {
    Binding {
      if case .property(let property) = field.key { state.editedProperty == property } else { false }
    } set: { shown in
      if !shown { state.editedProperty = nil }
    }
  }

  /// A narrow window has no room to aim at an edge; there the menu changes the width.
  private var resizes: Bool { ShadowDensity.current == .compact || sizeClass == .regular }

  @ViewBuilder
  private var content: some View {
    if ShadowDensity.current == .touch {
      Menu {
        GridColumnMenu(field: field, model: model, state: state).shadowMenuContent()
      } label: {
        label.contentShape(Rectangle())
      }
      .menuOrder(.fixed)
      .buttonStyle(.plain)
      .accessibilityLabel(name)
      .accessibilityValue(sortValue)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableColumn(field.key))
    } else {
      HStack(spacing: 0) {
        label
          .contentShape(Rectangle())
          .onTapGesture { select() }
          .gesture(reordering, isEnabled: !model.isLocked)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(name)
          .accessibilityValue(sortValue)
          .accessibilityAddTraits([.isHeader, .isButton])
          .accessibilityAction { select() }
          .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableColumn(field.key))
        Menu {
          GridColumnMenu(field: field, model: model, state: state).shadowMenuContent()
        } label: {
          Label(title: { Text("Column Options", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "chevron.down").imageScale(.small) }).labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .foregroundStyle(ShadowColor.textSecondary)
        .frame(width: 24, height: height)
        .opacity(isHovering ? 1 : 0)
        .help(Text("Column Options", tableName: "DatabaseLayouts"))
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableColumnMenu(field.key))
      }
      .background(state.movingColumn == field.key ? ShadowColor.accentSoft : isHovering ? ShadowColor.bgHover : .clear)
      .contextMenu { GridColumnMenu(field: field, model: model, state: state).shadowMenuContent() }
    }
  }

  private var label: some View {
    HStack(spacing: Spacing.space1) {
      Image(systemName: LayoutWords.symbol(of: field)).imageScale(.small).foregroundStyle(ShadowColor.textTertiary)
      name.lineLimit(1)
      if let sort {
        Image(systemName: sort.isAscending ? "arrow.up" : "arrow.down").imageScale(.small).foregroundStyle(ShadowColor.accentText)
      }
      Spacer(minLength: 0)
    }
    .shadowFont(.subheadline)
    .foregroundStyle(ShadowColor.textSecondary)
    .padding(.horizontal, Spacing.space2)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private var name: Text { Text(verbatim: LayoutWords.name(of: field)) }

  private var sortValue: Text {
    guard let sort else { return Text(verbatim: "") }
    return sort.isAscending ? Text("Sorted ascending", tableName: "DatabaseLayouts") : Text("Sorted descending", tableName: "DatabaseLayouts")
  }

  /// All cells of the column, from its first row.
  private func select() {
    let last = state.map.places.count - 1
    guard let top = state.map.cell(row: 0, column: column.index), let bottom = state.map.cell(row: last, column: column.index) else { return }
    state.select(from: top, to: bottom)
    state.takeFocus()
  }

  private var reordering: some Gesture {
    DragGesture(minimumDistance: 6, coordinateSpace: .named(GridState.space))
      .onChanged { value in
        let width = max(state.columns.width, state.scroll.place.viewport.width)
        state.dragColumn(field.key, at: state.scroll.axis.leading(value.location.x, in: width))
      }
      .onEnded { _ in state.dropColumn(model) }
  }

  private var edge: some View {
    Color.clear
      .frame(width: ShadowDensity.current == .compact ? 8 : 28)
      .contentShape(Rectangle())
      #if os(macOS)
        .pointerStyle(.columnResize)
      #endif
      .onTapGesture(count: 2) { LayoutActions(model).setWidth(nil, of: field.key) }
      .highPriorityGesture(
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
          .onChanged { value in
            let start = startWidth ?? column.width
            startWidth = start
            state.widths[field.key] = GridColumns.width(field, draggedTo: start + state.scroll.axis.distance(value.translation.width), scale: scale)
          }
          .onEnded { _ in
            startWidth = nil
            if let width = state.widths[field.key] { LayoutActions(model).setWidth(width, of: field.key) }
          }
      )
      .accessibilityHidden(true)
      .padding(.trailing, ShadowDensity.current == .compact ? -4 : -14)
  }
}

/// What each column works out, over all rows shown or over those of a group.
struct GridCalculations: View {
  let calculations: [FieldKey: ComputedValue]
  let model: DatabaseModel
  let state: GridState
  let columns: GridColumns
  let lookup: DatabaseLookup
  let height: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let window = state.window.clamped(to: 1..<max(columns.columns.count, 1))
    HStack(spacing: 0) {
      HStack(spacing: 0) {
        if columns.gutter > 0 { Color.clear.frame(width: columns.gutter, height: height) }
        if let first = columns.columns.first { cell(first) }
      }
      .background(ShadowColor.surfaceApp)
      .pinnedToLeadingEdge(direction)
      Color.clear.frame(width: columns.lead(before: window), height: 1)
      ForEach(columns.columns[window]) { cell($0) }
    }
    .frame(width: columns.width, height: height, alignment: .leading)
    .background(ShadowColor.surfaceApp)
    .overlay(alignment: .top) { ShadowColor.borderDefault.frame(height: 1) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Calculations", tableName: "DatabaseLayouts"))
  }

  private func cell(_ column: GridColumns.Column) -> some View {
    GridCalculationCell(column: column, value: calculations[column.id], model: model, lookup: lookup).frame(width: column.width, height: height)
  }
}

private struct GridCalculationCell: View {
  let column: GridColumns.Column
  let value: ComputedValue?
  let model: DatabaseModel
  let lookup: DatabaseLookup
  @State private var isHovering = false

  var body: some View {
    let function = model.view?.options.calculations[column.id]
    let isNewer = model.view?.options.hasUnknownCalculation(of: column.id) == true
    Menu {
      GridCalculationChoices(field: column.field, model: model).shadowMenuContent()
    } label: {
      HStack(spacing: Spacing.space1) {
        if let function, let value {
          GridCalculationText(function: function, value: value, field: column.field, lookup: lookup)
        } else if isNewer {
          Image(systemName: NewerVersion.symbol).foregroundStyle(ShadowColor.textSecondary)
        } else {
          Text("Calculate", tableName: "DatabaseLayouts").foregroundStyle(ShadowColor.textTertiary).opacity(isHovering || ShadowDensity.current == .touch ? 1 : 0)
        }
      }
      .shadowFont(.footnote)
      .lineLimit(1)
      .padding(.horizontal, Spacing.space2)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: column.field.shape == .number ? .trailing : .leading)
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .disabled(model.isLocked)
    .onHover { isHovering = $0 }
    .accessibilityLabel(Text("Calculation of \(LayoutWords.name(of: column.field))", tableName: "DatabaseLayouts"))
    .accessibilityValue(isNewer ? Text(NewerVersion.name) : spoken(function))
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableCalculate(column.id))
  }

  private func spoken(_ function: RollupFunction?) -> Text {
    guard let function, let value else { return Text("None", tableName: "DatabaseLayouts") }
    return Text(verbatim: RowSpeech.calculation(value, function, column.field, ValueText(shown: lookup)))
  }
}

/// `Sum 1,200`: what was worked out, then the result.
struct GridCalculationText: View {
  let function: RollupFunction
  let value: ComputedValue
  let field: DatabaseField
  let lookup: DatabaseLookup

  var body: some View {
    let result = ValueText(shown: lookup).string(for: value, of: function, in: field)
    HStack(spacing: Spacing.space1) {
      Text(LayoutWords.calculation(function)).foregroundStyle(ShadowColor.textSecondary)
      Text(verbatim: result.isEmpty ? "–" : result).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
    }
  }
}

/// The line that heads a group: its name, how many rows it has, and what its columns work out. A click folds it.
struct GridGroupRow: View {
  let group: RowGroup
  let isFolded: Bool
  let model: DatabaseModel
  let state: GridState
  let snapshot: DatabaseSnapshot
  let columns: GridColumns
  let height: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let window = state.window.clamped(to: 1..<max(columns.columns.count, 1))
    HStack(spacing: 0) {
      LayoutGroupHeading(group: group, isFolded: isFolded, model: model, folds: state.folds, snapshot: snapshot, identifier: DatabaseLayoutsAccessibilityID.tableGroup(group.key))
        .padding(.horizontal, Spacing.space2)
        .frame(width: columns.pinned, height: height, alignment: .leading)
        .background(isTargeted ? ShadowColor.accentSoft : .clear)
        .background(ShadowColor.surfaceApp)
        .pinnedToLeadingEdge(direction)
      Color.clear.frame(width: columns.lead(before: window), height: 1)
      ForEach(columns.columns[window]) { column in calculation(column).frame(width: column.width, height: height) }
    }
    .frame(width: columns.width, height: height, alignment: .leading)
    .background(isTargeted ? ShadowColor.accentSoft : .clear)
    .overlay(alignment: .bottom) { ShadowColor.borderDefault.frame(height: 1) }
    .accessibilityElement(children: .contain)
  }

  /// Rows dropped now would join this group without a place of their own in it.
  private var isTargeted: Bool { state.insertion.map { $0.group == group.key && $0.line == nil } ?? false }

  @ViewBuilder
  private func calculation(_ column: GridColumns.Column) -> some View {
    if let function = snapshot.view.options.calculations[column.id], let value = group.calculations[column.id] {
      GridCalculationText(function: function, value: value, field: column.field, lookup: snapshot.lookup)
        .shadowFont(.footnote)
        .lineLimit(1)
        .padding(.horizontal, Spacing.space2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: column.field.shape == .number ? .trailing : .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: LayoutWords.name(of: column.field)))
        .accessibilityValue(Text(verbatim: RowSpeech.calculation(value, function, column.field, ValueText(shown: snapshot.lookup))))
    } else {
      Color.clear
    }
  }
}

/// The line under the rows of a group where another one is added.
struct GridAdder: View {
  let group: RowGroup.Key?
  let model: DatabaseModel
  let columns: GridColumns
  let height: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    LayoutAddRowButton(identifier: DatabaseLayoutsAccessibilityID.tableNewRow(group)) { model.addRow(in: group) }
      .padding(.leading, columns.gutter + Spacing.space2)
      .frame(width: max(columns.pinned, 160), height: height, alignment: .leading)
      .background(ShadowColor.surfaceApp)
      .pinnedToLeadingEdge(direction)
      .frame(width: max(columns.width, 160), height: height, alignment: .leading)
      .overlay(alignment: .bottom) { ShadowColor.borderSubtle.frame(height: 1) }
  }
}
