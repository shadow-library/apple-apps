import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A row of a table. Only the columns in sight are drawn; the first one stays at the leading edge with the row's handle.
struct GridRowView: View {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel
  let state: GridState
  let columns: GridColumns
  let lookup: DatabaseLookup
  let wraps: Bool
  let height: CGFloat
  @State private var isHovering = false
  @Environment(\.layoutDirection) private var direction

  private var place: RowPlace { RowPlace(row: row.id, group: group) }

  var body: some View {
    let mark = state.mark(of: place)
    let isSelected = model.selection.contains(row.id)
    let window = state.window.clamped(to: 1..<max(columns.columns.count, 1))
    HStack(alignment: .top, spacing: 0) {
      HStack(alignment: .top, spacing: 0) {
        if columns.gutter > 0 {
          GridRowHandle(row: row, group: group, model: model, state: state, isSelected: isSelected, isHovering: isHovering)
            .frame(width: columns.gutter, height: height)
        }
        if let first = columns.columns.first { cell(first, mark) }
      }
      .background(rowColor(isSelected))
      .background(ShadowColor.surfaceApp)
      .pinnedToLeadingEdge(direction)
      Color.clear.frame(width: columns.lead(before: window), height: 1)
      ForEach(columns.columns[window]) { column in cell(column, mark) }
    }
    .frame(minHeight: height, maxHeight: wraps ? nil : height, alignment: .top)
    .frame(width: columns.width, alignment: .leading)
    .background(rowColor(isSelected))
    .overlay(alignment: .bottom) { ShadowColor.borderSubtle.frame(height: 1) }
    .onHover { isHovering = $0 }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: row)))
    .modifier(RowMoveActions(row: row.id, group: group, model: model))
  }

  private func cell(_ column: GridColumns.Column, _ mark: GridRowMark) -> some View {
    GridCellView(
      row: row, group: group, column: column, model: model, state: state, mark: mark, lookup: lookup, wraps: wraps, height: height, showsOpen: isHovering && column.index == 0)
  }

  private func rowColor(_ isSelected: Bool) -> Color {
    if isSelected { return ShadowColor.selectionRow }
    return isHovering ? ShadowColor.bgHover : .clear
  }
}

/// What a row is taken by: a grip to drag it or to select it, and its menu. On touch it only shows what is selected, since a long press on the row brings its menu.
struct GridRowHandle: View {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel
  let state: GridState
  let isSelected: Bool
  let isHovering: Bool

  private var place: RowPlace { RowPlace(row: row.id, group: group) }

  var body: some View {
    if ShadowDensity.current == .touch {
      Button {
        state.selectRow(place, model, extending: true, shifted: false)
      } label: {
        SelectionMark(isSelected: isSelected).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text("Select", tableName: "DatabaseLayouts"))
      .accessibilityAddTraits(isSelected ? .isSelected : [])
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableRowHandle(row.id))
    } else {
      HStack(spacing: 0) {
        Menu {
          LayoutRowMenu(row: row.id, group: group, model: model, insertsBeside: true).shadowMenuContent()
        } label: {
          Label(title: { Text("Row Actions", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "ellipsis") }).labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: Self.side, height: Self.side)
        .opacity(isHovering ? 1 : 0)
        .help(Text("Row Actions", tableName: "DatabaseLayouts"))
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableRowMenu(row.id))
        grip
      }
      .foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private var grip: some View {
    Group {
      if isSelected { SelectionMark(isSelected: true) } else { Image(systemName: "line.3.horizontal").opacity(isHovering ? 1 : 0) }
    }
    .frame(width: Self.side, height: Self.side)
    .contentShape(Rectangle())
    .onTapGesture { state.selectRow(place, model, extending: PointerModifiers.isExtending, shifted: PointerModifiers.isShifted) }
    .modifier(LayoutRowDrag(row: row, group: group, model: model))
    .help(Text("Drag to move the row, or click to select it", tableName: "DatabaseLayouts"))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("Select", tableName: "DatabaseLayouts"))
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { state.selectRow(place, model, extending: true, shifted: false) }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableRowHandle(row.id))
  }

  private static let side: CGFloat = 20
}

/// One cell: its value, or the editor while it is edited.
struct GridCellView: View {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let column: GridColumns.Column
  let model: DatabaseModel
  let state: GridState
  let mark: GridRowMark
  let lookup: DatabaseLookup
  let wraps: Bool
  let height: CGFloat
  let showsOpen: Bool

  private var place: CellPlace { CellPlace(row: row.id, field: column.id, group: group) }
  private var isTitle: Bool { column.id == .title }
  /// Where several rows are edited, one of them can hold a value that must be asked about.
  private var edited: ComputedValue {
    let rows = state.rows(editedAt: place)
    return rows.count > 1 && model.snapshot?.common(column.id, rows) == .unsupported ? .unsupported : row[column.id]
  }
  private var toggles: Bool { column.field.shape == .flag && column.field.isEditable }

  var body: some View {
    let isEditing = model.editing == place
    let isCursor = mark.cursor == column.index
    let isInBlock = mark.columns?.contains(column.index) == true
    Group {
      if isEditing {
        CellEditor(rows: state.rows(editedAt: place), field: column.field, value: edited, lookup: lookup, changes: model.changes, typed: state.typed) { exit in
          state.finishEditing(place, exit, model)
        }
        .onDisappear { state.editorHasGone(from: place, model) }
        .padding(.horizontal, Spacing.space2)
        .frame(width: column.width, alignment: .leading)
        .frame(minHeight: height)
        .background(ShadowColor.surfaceCard)
      } else {
        display
          .frame(width: column.width, alignment: alignment)
          .frame(minHeight: height, maxHeight: wraps ? nil : height, alignment: wraps ? .top : .center)
          .background(isInBlock ? ShadowColor.accentSoft : .clear)
          .contentShape(Rectangle())
          .modifier(GridCellGestures(row: row, place: place, model: model, state: state, opens: isTitle, toggles: toggles))
          .contextMenu { GridCellMenu(place: place, model: model, state: state).shadowMenuContent() }
      }
    }
    .overlay(alignment: .trailing) { ShadowColor.borderSubtle.frame(width: 1) }
    .overlay { if isEditing || isCursor { Rectangle().strokeBorder(ShadowColor.accent, lineWidth: 2).allowsHitTesting(false) } }
    .accessibilityElement(children: isEditing ? .contain : .ignore)
    .modifier(GridCellSpeech(row: row, field: column.field, lookup: lookup, isSelected: isCursor || isInBlock))
    .accessibilityAction { activate() }
    .accessibilityActions {
      if isTitle {
        Button {
          state.edit(place, model)
        } label: {
          Text("Rename", tableName: "DatabaseLayouts")
        }
      }
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableCell(row.id, column.id))
    .zIndex(isEditing ? 1 : 0)
  }

  @ViewBuilder
  private var display: some View {
    if isTitle {
      HStack(spacing: Spacing.space1) {
        LayoutRowTitle(row: row, lines: wraps ? nil : 1)
        Spacer(minLength: 0)
        if showsOpen, ShadowDensity.current == .compact { openButton }
      }
      .padding(.horizontal, Spacing.space2)
      .padding(.vertical, wraps ? Spacing.space2 : 0)
    } else {
      CellView(value: row[column.id], field: column.field, lookup: lookup, style: .table(wraps: wraps))
        .padding(.horizontal, Spacing.space2)
        .padding(.vertical, wraps ? Spacing.space2 : 0)
    }
  }

  private var openButton: some View {
    Button {
      model.open(row.id)
    } label: {
      Label(title: { Text("Open", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "arrow.up.left.and.arrow.down.right") })
        .labelStyle(.titleAndIcon)
        .shadowFont(.caption)
        .padding(.horizontal, Spacing.space2)
        .padding(.vertical, Spacing.space05)
        .background(ShadowColor.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).strokeBorder(ShadowColor.borderDefault) }
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.tableOpen(row.id))
  }

  private var alignment: Alignment { column.field.shape == .number ? .trailing : .leading }

  private func activate() {
    if isTitle { model.open(row.id) } else if toggles { GridEdits(model, state).toggle(place) } else { state.edit(place, model) }
  }
}

/// What a cell says: the name of its column, then its value. The title says itself.
private struct GridCellSpeech: ViewModifier {
  let row: DatabaseRow
  let field: DatabaseField
  let lookup: DatabaseLookup
  let isSelected: Bool

  func body(content: Content) -> some View {
    let isTitle = field.key == .title
    let value = isTitle ? "" : RowSpeech.value(row[field.key], field, ValueText(shown: lookup))
    content
      .accessibilityLabel(Text(verbatim: isTitle ? LayoutWords.title(of: row) : LayoutWords.name(of: field)))
      .accessibilityValue(value.isEmpty && !isTitle ? Text("Empty", tableName: "DatabaseLayouts") : Text(verbatim: value))
      .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }
}

/// A click selects a cell and a second one opens it; a tap opens it at once, and on a title goes to the page.
private struct GridCellGestures: ViewModifier {
  let row: DatabaseRow
  let place: CellPlace
  let model: DatabaseModel
  let state: GridState
  let opens: Bool
  let toggles: Bool

  func body(content: Content) -> some View {
    #if os(macOS)
      content
        .gesture(TapGesture(count: 2).onEnded { if !toggles { state.edit(place, model) } })
        .simultaneousGesture(TapGesture().onEnded { click() })
        .simultaneousGesture(
          DragGesture(minimumDistance: 4, coordinateSpace: .named(GridState.space))
            .onChanged { value in
              let x = state.scroll.axis.leading(value.location.x, in: max(state.columns.width, state.scroll.place.viewport.width))
              state.dragSelection(from: place, at: CGPoint(x: x, y: value.location.y))
            }
            .onEnded { _ in state.scroll.stop() })
    #else
      if opens {
        // A long press lifts the whole row by its title.
        content.onTapGesture(perform: tap).modifier(LayoutRowDrag(row: row, group: place.group, model: model))
      } else {
        content.onTapGesture(perform: tap)
      }
    #endif
  }

  #if os(macOS)
    private func click() {
      let isExtending = PointerModifiers.isShifted
      state.select(place, extending: isExtending)
      state.takeFocus()
      if toggles, !isExtending { GridEdits(model, state).toggle(place) }
    }
  #else
    private func tap() {
      if !model.selection.isEmpty { return state.selectRow(RowPlace(row: place.row, group: place.group), model, extending: true, shifted: false) }
      state.select(place)
      if opens { model.open(place.row) } else if toggles { GridEdits(model, state).toggle(place) } else { state.edit(place, model) }
    }
  #endif
}
