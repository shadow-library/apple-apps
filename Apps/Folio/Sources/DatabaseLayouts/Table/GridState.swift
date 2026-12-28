import FolioCore
import Observation
import ShadowDesignSystem
import SwiftUI

/// What one row of a table shows of the selection. Each row watches its own, so moving the cursor redraws the two rows it leaves and reaches, not all of them.
@MainActor
@Observable
final class GridRowMark {
  /// The selected columns, and the one the keyboard is in.
  fileprivate(set) var columns: ClosedRange<Int>?
  fileprivate(set) var cursor: Int?

  fileprivate func set(_ columns: ClosedRange<Int>?, _ cursor: Int?) {
    if self.columns != columns { self.columns = columns }
    if self.cursor != cursor { self.cursor = cursor }
  }
}

/// A table on screen: where it is scrolled to, which cells are selected, what is typed into them and what is being dragged.
@MainActor
@Observable
final class GridState {
  /// The space of what is scrolled, in which lines and pointers are measured.
  nonisolated static let space = "folio-grid"

  let scroll = ScrollDriver()
  let folds = GroupFolds()
  @ObservationIgnored let frames = ItemFrames<GridLine.ID>()

  /// The columns that are drawn beside the first one.
  private(set) var window: Range<Int> = 1..<1
  @ObservationIgnored private(set) var selection: GridSelection?
  @ObservationIgnored private var marks: [RowPlace: GridRowMark] = [:]
  /// What was typed over a cell to start editing it.
  var typed: String?
  /// All the rows an edit is for, when it is for more than the cell's own.
  private(set) var editedRows: [PageID] = []
  private(set) var insertion: GridInsertion?
  /// Widths while a column's edge is dragged and until the view has stored the last one.
  var widths: [FieldKey: Int] = [:]
  /// The column whose heading is dragged, and the place it would go to.
  private(set) var movingColumn: FieldKey?
  private(set) var columnInsertion: Int?
  /// The property whose settings are open under its heading.
  var editedProperty: PropertyID?

  @ObservationIgnored private(set) var map = GridMap(rows: [], groups: [], fields: [])
  @ObservationIgnored private var source: (snapshot: DatabaseSnapshot, folded: Set<RowGroup.Key>)?
  @ObservationIgnored var columns = GridColumns([], viewport: 0)
  @ObservationIgnored var rowHeight: CGFloat = 32
  /// Rows as they were clicked last, for a selection with Shift.
  @ObservationIgnored private var lastSelected: RowPlace?
  /// Counts up whenever the keyboard should go to the cells.
  private(set) var focusRequests = 0
  /// A paste that takes a while.
  var isPasting = false

  /// Kept until the rows or a fold change, since a table with thousands of rows is drawn again for much less.
  func map(_ snapshot: DatabaseSnapshot, _ folded: Set<RowGroup.Key>) -> GridMap {
    if let source, source.folded == folded, source.snapshot == snapshot { return map }
    source = (snapshot, folded)
    map = GridMap(rows: snapshot.rows, groups: snapshot.groups, folded: folded, fields: snapshot.columns.map(\.key))
    marks = marks.filter { map.index(of: $0.key) != nil }
    refreshMarks()
    return map
  }

  func scrolled(_ place: ScrollPlace, drawsAll: Bool) {
    let window = drawsAll ? min(1, columns.columns.count)..<columns.columns.count : columns.window(offset: place.offset.x, viewport: place.viewport.width)
    if window != self.window { self.window = window }
  }

  // Selected cells

  func mark(of place: RowPlace) -> GridRowMark {
    if let mark = marks[place] { return mark }
    let mark = GridRowMark()
    marks[place] = mark
    update(mark, of: place)
    return mark
  }

  func select(_ place: CellPlace?, extending: Bool = false, reveals: Bool = false) {
    if extending, let place, let selection { self.selection = GridSelection(selection.anchor, to: place) } else { selection = place.map { GridSelection($0) } }
    refreshMarks()
    if reveals, let place { reveal(place) }
  }

  func select(from anchor: CellPlace, to head: CellPlace) {
    selection = GridSelection(anchor, to: head)
    refreshMarks()
  }

  var block: GridBlock? { selection.flatMap(map.block) }

  private func refreshMarks() { for (place, mark) in marks { update(mark, of: place) } }

  private func update(_ mark: GridRowMark, of place: RowPlace) {
    guard let selection, let block, let row = map.index(of: place), block.rows.contains(row) else { return mark.set(nil, nil) }
    let anchor = map.position(of: selection.anchor)
    mark.set(block.isSingle ? nil : block.columns, anchor?.row == row ? anchor?.column : nil)
  }

  func takeFocus() { focusRequests += 1 }

  // Selected rows

  /// Selects a row, with Command one more, and with Shift all from the last one.
  func selectRow(_ place: RowPlace, _ model: DatabaseModel, extending: Bool, shifted: Bool) {
    if shifted, let lastSelected {
      model.selection.formUnion(map.rows(from: lastSelected, to: place))
    } else if extending || model.selection == [place.row] {
      LayoutActions(model).toggle(place.row)
    } else {
      model.selection = [place.row]
    }
    lastSelected = place
  }

  // Editing

  /// Opens a cell, for its own row or for all those given.
  func edit(_ place: CellPlace, _ model: DatabaseModel, typed: String? = nil, rows: [PageID] = []) {
    guard map.position(of: place) != nil, model.snapshot?.field(place.field)?.isEditable == true else { return }
    if selection?.anchor != place { select(place) }
    self.typed = typed
    editedRows = rows.isEmpty ? [place.row] : rows
    model.editing = place
    reveal(place)
  }

  /// The rows an editor in a cell writes to. An edit that began elsewhere, as after adding a row, is for that row alone.
  func rows(editedAt place: CellPlace) -> [PageID] { selection?.anchor == place && editedRows.contains(place.row) ? editedRows : [place.row] }

  /// The editor went out of sight with its cell and saved what it held. When it comes back it goes on from that, and not from what was typed to start it.
  func editorHasGone(from place: CellPlace, _ model: DatabaseModel) { if model.editing == place { typed = nil } }

  func finishEditing(_ place: CellPlace, _ exit: CellExit, _ model: DatabaseModel) {
    // A click into another cell can have opened that one already.
    if model.editing == place { model.editing = nil }
    typed = nil
    editedRows = []
    switch exit {
    case .done, .cancelled: if selection == nil { select(place) }
    case .next: if let next = map.next(place, by: 1) { select(next, reveals: true) }
    case .previous: if let previous = map.next(place, by: -1) { select(previous, reveals: true) }
    }
  }

  // Scrolling

  /// What the headings, the calculations and the first column cover of the viewport.
  var covered: EdgeInsets { EdgeInsets(top: rowHeight, leading: columns.pinned, bottom: rowHeight, trailing: 0) }

  func reveal(_ place: CellPlace) {
    let id = GridLine.ID.row(RowPlace(row: place.row, group: place.group))
    guard let line = map.line(of: id), let column = columns[place.field] else { return }
    var covered = covered
    if column.index == 0 { covered.leading = 0 }
    let frame = frame(of: id, line)
    let across = column.index == 0 ? CGRect(x: scroll.place.offset.x, y: 0, width: 1, height: 1) : CGRect(x: column.start, y: 0, width: column.width, height: 1)
    scroll.reveal(CGRect(x: across.minX, y: frame.minY, width: across.width, height: frame.height), covered: covered)
  }

  /// Brings the heading of a column out from under the first one, as for the settings that open below it.
  func reveal(_ field: FieldKey) {
    guard let column = columns[field], column.index > 0 else { return }
    scroll.reveal(CGRect(x: column.start, y: scroll.place.offset.y, width: column.width, height: 1), covered: EdgeInsets(top: 0, leading: columns.pinned, bottom: 0, trailing: 0))
  }

  /// A line that is not loaded has no frame yet. The nearest one above tells where it is, since those below have not been told yet that a new row pushed them down.
  func frame(of id: GridLine.ID, _ line: Int) -> CGRect {
    if let frame = frames[id] { return frame }
    let loaded = frames.frames.compactMap { entry in map.line(of: entry.key).map { (line: $0, frame: entry.value) } }
    let near = loaded.filter { $0.line < line }.max { $0.line < $1.line } ?? loaded.min { $0.line < $1.line }
    let (known, top) = near.map { ($0.line, $0.frame.minY) } ?? (0, rowHeight)
    return CGRect(x: 0, y: top + CGFloat(line - known) * rowHeight, width: 1, height: rowHeight)
  }

  // Dragging rows

  /// The loaded lines from top to bottom.
  private var lines: [(id: GridLine.ID, frame: CGRect)] { frames.ordered.filter { map.line(of: $0.id) != nil } }

  func item(at y: CGFloat) -> (item: GridLine, isLowerHalf: Bool)? {
    let lines = lines
    guard let (index, isLowerHalf) = FrameSearch.item(at: y, in: lines), let line = map.line(of: lines[index].id) else { return nil }
    return (map.items[line], isLowerHalf)
  }

  /// Shows where rows dropped at a point of the viewport would go, and says whether they can.
  func dragRows(at point: CGPoint, _ model: DatabaseModel, _ snapshot: DatabaseSnapshot) -> Bool {
    guard let (rows, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    let actions = LayoutActions(model)
    let place = { [self] () -> GridInsertion? in
      guard let (item, isLowerHalf) = item(at: scroll.content(at: point).y) else { return nil }
      guard let insertion = GridInsertion(on: item, isLowerHalf: isLowerHalf, arranges: actions.canArrange) else { return nil }
      return actions.canDrop(rows, from: source, to: insertion.group, snapshot) ? insertion : nil
    }
    let update = { @MainActor [self] in
      let new = place()
      if new != insertion { insertion = new }
    }
    update()
    scroll.follow(point, .vertical, covered: covered, update)
    return insertion != nil
  }

  func stopDraggingRows() {
    scroll.stop()
    if insertion != nil { insertion = nil }
  }

  func dropRows(_ model: DatabaseModel) -> Bool {
    guard let insertion, let (rows, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    LayoutActions(model).drop(rows, from: source, to: insertion.group, at: insertion.spot)
    return true
  }

  /// Where the mark of a drop stands in the content; nil when it marks a whole group.
  func position(of insertion: GridInsertion) -> CGFloat? {
    guard let line = insertion.line, let frame = frames[line] else { return nil }
    return insertion.isBelow ? frame.maxY : frame.minY
  }

  // Dragging a selection

  func dragSelection(from anchor: CellPlace, at content: CGPoint) {
    func extend(to content: CGPoint) {
      guard let column = columns.index(at: content.x, offset: scroll.place.offset.x), let (item, _) = item(at: content.y), case .row(let place) = item.id else { return }
      let head = CellPlace(row: place.row, field: map.fields[min(column, map.fields.count - 1)], group: place.group)
      if selection != GridSelection(anchor, to: head) { select(from: anchor, to: head) }
    }
    extend(to: content)
    let place = scroll.place
    let point = CGPoint(x: content.x - place.offset.x, y: content.y - place.offset.y)
    // The driver takes points as gestures give them, from the left.
    scroll.follow(CGPoint(x: scroll.axis.leading(point.x, in: place.viewport.width), y: point.y), [.horizontal, .vertical], covered: covered) { [weak self] in
      guard let self else { return }
      extend(to: scroll.place.content(at: point))
    }
  }

  // Dragging a column

  func dragColumn(_ field: FieldKey, at x: CGFloat) {
    let place = scroll.place
    let shown = x - place.offset.x
    let update = { @MainActor [self] in
      let insertion = columns.insertion(at: scroll.place.offset.x + shown, offset: scroll.place.offset.x)
      if insertion != columnInsertion { columnInsertion = insertion }
    }
    if movingColumn != field { movingColumn = field }
    update()
    scroll.follow(
      CGPoint(x: scroll.axis.leading(shown, in: place.viewport.width), y: place.viewport.height / 2), .horizontal,
      covered: EdgeInsets(top: 0, leading: columns.pinned, bottom: 0, trailing: 0), update)
  }

  func dropColumn(_ model: DatabaseModel) {
    defer { stopDraggingColumn() }
    guard let movingColumn, let columnInsertion, let spot = columns.spot(for: movingColumn, at: columnInsertion) else { return }
    LayoutActions(model).moveColumn(movingColumn, to: spot)
  }

  func stopDraggingColumn() {
    scroll.stop()
    movingColumn = nil
    columnInsertion = nil
  }
}
