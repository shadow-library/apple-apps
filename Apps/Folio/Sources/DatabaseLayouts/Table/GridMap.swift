import FolioCore

/// One line of a table.
nonisolated struct GridItem: Identifiable, Equatable {
  enum ID: Hashable, Sendable {
    case group(RowGroup.Key)
    case row(RowPlace)
    case adder(RowGroup.Key?)
  }

  let id: ID
  /// The row of a line that shows one.
  var row: DatabaseRow?
  /// The group of a line that heads one.
  var group: RowGroup?
}

/// The cells between two corners, by the places of rows and columns on screen.
nonisolated struct GridBlock: Equatable {
  let rows: ClosedRange<Int>
  let columns: ClosedRange<Int>

  var isSingle: Bool { rows.count == 1 && columns.count == 1 }
}

/// Where the keyboard is in a table, and where a selection that was drawn out from there ends.
nonisolated struct GridSelection: Equatable {
  /// The cell the selection started from; typing and Return go to it.
  var anchor: CellPlace
  var head: CellPlace

  init(_ anchor: CellPlace, to head: CellPlace? = nil) {
    self.anchor = anchor
    self.head = head ?? anchor
  }
}

/// A table as it lies on screen, line by line, and the ways the keyboard takes through its cells.
nonisolated struct GridMap: Equatable {
  let items: [GridItem]
  let places: [RowPlace]
  let fields: [FieldKey]
  private let positions: [RowPlace: Int]
  private let lines: [GridItem.ID: Int]

  init(rows: [DatabaseRow], groups: [RowGroup], folded: Set<RowGroup.Key> = [], fields: [FieldKey], adds: Bool = true) {
    var items = [GridItem]()
    if groups.isEmpty {
      items = rows.map { GridItem(id: .row(RowPlace(row: $0.id, group: nil)), row: $0) }
      if adds { items.append(GridItem(id: .adder(nil))) }
    } else {
      for group in groups {
        items.append(GridItem(id: .group(group.key), group: group))
        guard !folded.contains(group.key) else { continue }
        items += group.rows.map { GridItem(id: .row(RowPlace(row: $0.id, group: group.key)), row: $0) }
        if adds { items.append(GridItem(id: .adder(group.key))) }
      }
    }
    self.items = items
    self.fields = fields
    places = items.compactMap { item in if case .row(let place) = item.id { place } else { nil } }
    positions = Dictionary(uniqueKeysWithValues: places.enumerated().map { ($1, $0) })
    lines = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) })
  }

  /// The line of an item, counted from the top with the group headings.
  func line(of id: GridItem.ID) -> Int? { lines[id] }

  func position(of place: CellPlace) -> (row: Int, column: Int)? {
    guard let row = positions[RowPlace(row: place.row, group: place.group)], let column = fields.firstIndex(of: place.field) else { return nil }
    return (row, column)
  }

  func index(of place: RowPlace) -> Int? { positions[place] }

  func cell(row: Int, column: Int) -> CellPlace? {
    guard places.indices.contains(row), fields.indices.contains(column) else { return nil }
    return CellPlace(row: places[row].row, field: fields[column], group: places[row].group)
  }

  var first: CellPlace? { cell(row: 0, column: 0) }

  /// Nil while one of its corners is not on screen, as after a filter hid it.
  func block(_ selection: GridSelection) -> GridBlock? {
    guard let anchor = position(of: selection.anchor), let head = position(of: selection.head) else { return nil }
    return GridBlock(rows: min(anchor.row, head.row)...max(anchor.row, head.row), columns: min(anchor.column, head.column)...max(anchor.column, head.column))
  }

  /// The cell so many rows and columns away, or the last one on that way.
  func moved(_ place: CellPlace, rows: Int = 0, columns: Int = 0) -> CellPlace? {
    guard let (row, column) = position(of: place) else { return first }
    return cell(row: min(max(row + rows, 0), places.count - 1), column: min(max(column + columns, 0), fields.count - 1))
  }

  /// The next cell in reading order, which goes on in the next row after the last column; nil after the last cell of all.
  func next(_ place: CellPlace, by step: Int) -> CellPlace? {
    guard let (row, column) = position(of: place) else { return first }
    let index = row * fields.count + column + step
    guard index >= 0, index < places.count * fields.count else { return nil }
    return cell(row: index / fields.count, column: index % fields.count)
  }

  /// The rows of a block from top to bottom. One that stands in several of its groups counts once.
  func rows(in block: GridBlock) -> [PageID] {
    var seen = Set<PageID>()
    return places[block.rows].map(\.row).filter { seen.insert($0).inserted }
  }

  func fields(in block: GridBlock) -> [FieldKey] { Array(fields[block.columns]) }

  /// Every row between two, for a selection drawn with Shift.
  func rows(from first: RowPlace, to last: RowPlace) -> [PageID] {
    guard let start = positions[first], let end = positions[last] else { return [last.row] }
    return places[min(start, end)...max(start, end)].map(\.row)
  }
}

/// Where rows that are being dragged over a table would go.
nonisolated struct GridInsertion: Equatable {
  let group: RowGroup.Key?
  /// Nil when only the group changes, since the view keeps its rows in an order of its own.
  let spot: ListSpot<PageID>?
  /// The line the mark belongs to, and whether it stands above or below it. Nil marks the whole group.
  let line: GridItem.ID?
  let isBelow: Bool

  /// What a drop on a line means. `arranges` is whether the owner’s own order shows.
  init?(on item: GridItem, isLowerHalf: Bool, arranges: Bool) {
    switch item.id {
    case .row(let place):
      group = place.group
      spot = arranges ? (isLowerHalf ? .after(place.row) : .before(place.row)) : nil
      line = arranges ? item.id : nil
      isBelow = isLowerHalf
    case .group(let key):
      group = key
      let first = item.group?.rows.first?.id
      spot = arranges ? first.map { .before($0) } : nil
      line = nil
      isBelow = true
    case .adder(let key):
      group = key
      spot = arranges ? .last : nil
      line = arranges ? item.id : nil
      isBelow = false
    }
  }
}
