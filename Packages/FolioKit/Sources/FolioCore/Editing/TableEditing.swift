import ShadowCore

/// A table as it is drawn. A cell whose column another device took away while it was being filled still has its words, so its column is shown again, after the others.
public struct TableGrid: Hashable, Sendable {
  public let table: BlockID
  public let columns: [TableColumn]
  public let rows: [BlockID]
}

public enum CellDirection: Hashable, Sendable {
  case next
  case previous
  case above
  case below
}

extension TableColumn {
  static func newID(_ id: BlockID) -> String { String(id.text.suffix(12)) }
}

extension BlockTree {
  /// A row whose table another device took away while the row was being filled is a table of its own, in which only the words can be changed.
  public func table(_ id: BlockID) -> TableGrid? {
    guard let block = self[id] else { return nil }
    if block.type == .tableRow, ownTable(of: id) == nil { return TableGrid(table: id, columns: block.attributes.cells.keys.sorted().map { TableColumn(id: $0) }, rows: [id]) }
    guard block.type == .table else { return nil }
    let rows = children(of: id).filter { type(of: $0) == .tableRow }
    var known = Set<String>()
    let declared = block.attributes.tableColumns.filter { known.insert($0.id).inserted }
    var lost = Set<String>()
    for row in rows { for column in self[row]?.attributes.cells.keys ?? [:].keys where !known.contains(column) { lost.insert(column) } }
    return TableGrid(table: id, columns: declared + lost.sorted().map { TableColumn(id: $0) }, rows: rows)
  }

  func ownTable(of row: BlockID) -> BlockID? { parent(of: row).flatMap { type(of: $0) == .table ? $0 : nil } }

  /// The cell beside another one; next and previous go on in the next row. Nil at the edges of the table.
  public func cell(_ direction: CellDirection, of place: TextPlace) -> TextPlace? {
    guard case .cell(let row, let column) = place, let grid = table(ownTable(of: row) ?? row), let line = grid.rows.firstIndex(of: row),
      let index = grid.columns.firstIndex(where: { $0.id == column })
    else { return nil }
    let target =
      switch direction {
      case .next: index + 1 < grid.columns.count ? (line, index + 1) : (line + 1, 0)
      case .previous: index > 0 ? (line, index - 1) : (line - 1, grid.columns.count - 1)
      case .above: (line - 1, index)
      case .below: (line + 1, index)
      }
    guard grid.rows.indices.contains(target.0) else { return nil }
    return .cell(grid.rows[target.0], column: grid.columns[target.1].id)
  }

  fileprivate mutating func setColumns(_ columns: [TableColumn], of table: BlockID) { update(table) { $0.attributes.tableColumns = columns } }
}

extension EditorState {
  public static let newTableRows = 1...100
  public static let newTableColumns = 1...20

  @discardableResult
  public mutating func insertTable(rows: Int = 3, columns: Int = 3, hasHeaderRow: Bool = true, at id: BlockID? = nil) -> EditorSelection? {
    let width = min(max(columns, Self.newTableColumns.lowerBound), Self.newTableColumns.upperBound)
    let height = min(max(rows, Self.newTableRows.lowerBound), Self.newTableRows.upperBound)
    var table = tableBranch(Array(repeating: Array(repeating: RichText.empty, count: width), count: height))
    table.block.attributes.hasHeaderRow = hasHeaderRow
    return insertBlock(table, at: id)
  }

  /// Adds an empty row before the one at an index, or at the end.
  @discardableResult
  public mutating func addRow(to table: BlockID, at index: Int? = nil) -> EditorSelection? {
    guard tree.type(of: table) == .table, let grid = tree.table(table), let first = grid.columns.first else { return nil }
    let row = Block(id: newID(), .tableRow)
    let column = selectedColumn(in: grid) ?? first.id
    return perform { tree in
      tree.insert([BlockBranch(row)], at: BlockPosition(parent: table, index: index ?? grid.rows.count))
      return .text(TextSelection(.cell(row.id, column: column), caret: 0))
    }
  }

  /// Takes a row out with its words; the last one takes the table with it.
  @discardableResult
  public mutating func removeRow(_ row: BlockID) -> EditorSelection? {
    guard tree.type(of: row) == .tableRow else { return nil }
    guard let grid = tree.ownTable(of: row).flatMap(tree.table), let index = grid.rows.firstIndex(of: row) else { return delete([row]) }
    guard grid.rows.count > 1 else { return remove(grid) }
    let neighbor = grid.rows[index + 1 < grid.rows.count ? index + 1 : index - 1]
    let column = selectedColumn(in: grid) ?? grid.columns.first?.id
    return perform { tree in
      tree.remove(row)
      return column.map { .text(TextSelection(.cell(neighbor, column: $0), caret: 0)) } ?? .blocks([grid.table])
    }
  }

  /// Moves a row to an index, counted before the move.
  @discardableResult
  public mutating func moveRow(_ row: BlockID, to index: Int) -> EditorSelection? {
    guard let table = tree.ownTable(of: row) else { return nil }
    return move([row], to: BlockPosition(parent: table, index: index))
  }

  @discardableResult
  public mutating func addColumn(to table: BlockID, at index: Int? = nil) -> EditorSelection? {
    guard tree.type(of: table) == .table, let grid = tree.table(table), let first = grid.rows.first else { return nil }
    let column = TableColumn(id: TableColumn.newID(newID()))
    let row = selectedRow(in: grid) ?? first
    return perform { tree in
      var columns = grid.columns
      columns.insert(column, at: min(max(index ?? columns.count, 0), columns.count))
      tree.setColumns(columns, of: table)
      return .text(TextSelection(.cell(row, column: column.id), caret: 0))
    }
  }

  /// Takes a column out with its words; the last one takes the table with it.
  @discardableResult
  public mutating func removeColumn(_ column: String, of table: BlockID) -> EditorSelection? {
    guard tree.type(of: table) == .table, let grid = tree.table(table), let index = grid.columns.firstIndex(where: { $0.id == column }) else { return nil }
    guard grid.columns.count > 1, let row = selectedRow(in: grid) ?? grid.rows.first else { return remove(grid) }
    let neighbor = grid.columns[index + 1 < grid.columns.count ? index + 1 : index - 1].id
    return perform { tree in
      for row in grid.rows { if tree[row]?.attributes.json(at: .cell(column: column)) != nil { tree.setText(.empty, at: .cell(row, column: column)) } }
      tree.setColumns(grid.columns.filter { $0.id != column }, of: table)
      return .text(TextSelection(.cell(row, column: neighbor), caret: 0))
    }
  }

  /// Moves a column to an index, counted before the move.
  @discardableResult
  public mutating func moveColumn(_ column: String, of table: BlockID, to index: Int) -> EditorSelection? {
    guard tree.type(of: table) == .table, let grid = tree.table(table), let from = grid.columns.firstIndex(where: { $0.id == column }) else { return nil }
    let selection = selection
    return perform { tree in
      var columns = grid.columns
      let moved = columns.remove(at: from)
      columns.insert(moved, at: min(max(index > from ? index - 1 : index, 0), columns.count))
      guard columns != grid.columns else { return nil }
      tree.setColumns(columns, of: table)
      return selection
    }
  }

  /// A column's width in points; nil shares what is left.
  @discardableResult
  public mutating func setWidth(_ width: Int?, ofColumn column: String, of table: BlockID) -> EditorSelection? {
    guard tree.type(of: table) == .table, let grid = tree.table(table), grid.columns.contains(where: { $0.id == column }) else { return nil }
    let selection = selection
    return perform { tree in
      let columns = grid.columns.map { shown in
        guard shown.id == column else { return shown }
        var changed = shown
        changed.width = width.map { min(max($0, 40), 2000) }
        return changed
      }
      tree.setColumns(columns, of: table)
      return selection
    }
  }

  @discardableResult
  public mutating func setHeader(row: Bool? = nil, column: Bool? = nil, of table: BlockID) -> EditorSelection? {
    guard tree.type(of: table) == .table else { return nil }
    return updateAttributes(of: [table]) { attributes in
      if let row { attributes.hasHeaderRow = row }
      if let column { attributes.hasHeaderColumn = column }
    }
  }

  /// Tab, Shift-Tab and the arrows from the cell with the caret. Tab in the last cell adds a row. Nil at the table's edges, where the arrows leave it.
  @discardableResult
  public mutating func moveToCell(_ direction: CellDirection) -> EditorSelection? {
    guard case .text(let current) = selection, case .cell(let row, _) = current.place, tree.type(of: row) == .tableRow else { return nil }
    if let place = tree.cell(direction, of: current.place) { return land(.text(TextSelection(place, caret: tree.text(at: place)?.length ?? 0))) }
    guard direction == .next, let table = tree.ownTable(of: row), let first = tree.table(table)?.columns.first else { return nil }
    let added = Block(id: newID(), .tableRow)
    return perform { tree in
      tree.insert([BlockBranch(added)], at: tree.end(of: table))
      return .text(TextSelection(.cell(added.id, column: first.id), caret: 0))
    }
  }

  /// Fills cells from the one with the caret on, to the right and down, with as many new rows and columns as the grid needs. Outside a table it makes one.
  @discardableResult
  public mutating func paste(grid: [[RichText]]) -> EditorSelection? {
    let width = grid.map(\.count).max() ?? 0
    guard width > 0 else { return nil }
    guard case .text(let current) = selection, case .cell(let row, let column) = current.place, let shown = tree.ownTable(of: row).flatMap(tree.table),
      let top = shown.rows.firstIndex(of: row), let left = shown.columns.firstIndex(where: { $0.id == column })
    else { return insertBlock(tableBranch(grid.map { $0 + Array(repeating: .empty, count: width - $0.count) })) }
    if grid.count == 1, width == 1, let text = grid.first?.first { return replaceText(at: current, with: text) }
    let newRows = (0..<max(top + grid.count - shown.rows.count, 0)).map { _ in Block(id: newID(), .tableRow) }
    let newColumns = (0..<max(left + width - shown.columns.count, 0)).map { _ in TableColumn(id: TableColumn.newID(newID())) }
    let (rows, columns) = (shown.rows + newRows.map(\.id), shown.columns + newColumns)
    return perform { tree in
      tree.insert(newRows.map { BlockBranch($0) }, at: BlockPosition(parent: shown.table, index: shown.rows.count))
      if !newColumns.isEmpty { tree.setColumns(columns, of: shown.table) }
      var last = TextSelection(current.place, caret: 0)
      for (line, cells) in grid.enumerated() {
        for (index, text) in cells.enumerated() {
          let place = TextPlace.cell(rows[top + line], column: columns[left + index].id)
          if tree.text(at: place) != text { tree.setText(text, at: place) }
          last = TextSelection(place, caret: text.length)
        }
      }
      return .text(last)
    }
  }

  func tableBranch(_ grid: [[RichText]]) -> BlockBranch {
    let columns = (0..<(grid.first?.count ?? 0)).map { _ in TableColumn(id: TableColumn.newID(newID())) }
    var table = Block(id: newID(), .table)
    table.attributes.tableColumns = columns
    return BlockBranch(
      table,
      grid.map { cells in
        var row = Block(id: newID(), .tableRow)
        let filled = zip(columns, cells).filter { !$1.isEmpty }.map { ($0.id, $1) }
        if !filled.isEmpty { row.attributes.cells = Dictionary(filled) { first, _ in first } }
        return BlockBranch(row)
      })
  }

  /// Takes a table away, but not a block that a merge left in it.
  private mutating func remove(_ grid: TableGrid) -> EditorSelection? {
    let target = focus(without: [grid.table])
    return perform { tree in
      tree.removeAll(grid.rows)
      tree.tidy(grid.table)
      return target
    }
  }

  private func selectedColumn(in grid: TableGrid) -> String? {
    guard case .text(let current) = selection, case .cell(let row, let column) = current.place, grid.rows.contains(row) else { return nil }
    return column
  }

  private func selectedRow(in grid: TableGrid) -> BlockID? {
    guard case .text(let current) = selection, case .cell(let row, _) = current.place, grid.rows.contains(row) else { return nil }
    return row
  }
}

/// Cells as spreadsheets copy them: tabs between cells, line breaks between rows, and quotes around a cell that holds either.
public enum GridText {
  public static func rows(_ text: String) -> [[RichText]] {
    var rows = [[RichText]]()
    var row = [RichText]()
    var cell = ""
    var isQuoted = false
    var characters = Substring(text)
    func closeCell() {
      row.append(RichText(cell))
      cell = ""
    }
    func closeRow() {
      closeCell()
      rows.append(row)
      row = []
    }
    while let character = characters.popFirst() {
      switch character {
      case "\"" where isQuoted:
        if characters.first == "\"" { cell.append(characters.removeFirst()) } else { isQuoted = false }
      case "\"" where cell.isEmpty && closesQuote(characters): isQuoted = true
      case _ where isQuoted: cell += character == "\r\n" ? "\n" : String(character)
      case "\t": closeCell()
      case "\n", "\r\n", "\r": closeRow()
      default: cell.append(character)
      }
    }
    if !cell.isEmpty || !row.isEmpty { closeRow() }
    return rows
  }

  /// A cell that only starts with a quotation mark is not quoted.
  private static func closesQuote(_ rest: Substring) -> Bool {
    var rest = rest
    while let end = rest.firstIndex(of: "\"") {
      rest = rest[rest.index(after: end)...]
      guard rest.first == "\"" else { return rest.isEmpty || ["\t", "\n", "\r\n", "\r"].contains(rest.first) }
      rest.removeFirst()
    }
    return false
  }
}
