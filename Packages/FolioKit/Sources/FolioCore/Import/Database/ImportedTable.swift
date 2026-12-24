import Foundation

/// What a table holds in one place: its words and, from a web page, its options, files and links.
struct ImportCell: Hashable, Sendable {
  let plain: String
  let rich: HTMLCell?
  /// The entries of a list, which a row's own file writes one by one.
  let entries: [String]?

  init(_ text: String, entries: [String]? = nil) {
    plain = text
    rich = nil
    self.entries = entries
  }

  init(_ cell: HTMLCell) {
    plain = cell.text.plain
    rich = cell
    entries = nil
  }

  /// A web page draws a check box where a table file has a word.
  var isEmpty: Bool { rich?.isChecked == nil && rich?.files.isEmpty ?? true && plain.allSatisfy(\.isWhitespace) }
  var text: RichText { rich?.text ?? RichText(plain) }

  /// The words with the names of the files, for a place that holds words alone.
  var shown: RichText {
    let names = (rich?.files ?? []).map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
    return names.isEmpty ? text : text.isEmpty ? RichText(names) : text + RichText("\n" + names)
  }
}

/// A database as its files tell it, before its columns have types. The column of titles stands apart.
struct ImportedTable: Sendable {
  struct Row: Sendable {
    var title: String
    /// One for each column.
    var cells: [ImportCell]
    /// The page the row is.
    var node: Int?
  }

  static let empty = ImportCell("")

  var columns = [HTMLTable.Column]()
  var rows = [Row]()
  var prefersDecimalComma = false
  /// The names of the columns a view showed, in its order; nil shows all.
  var shown: [String]?
  /// Columns that hold lists, as the rows' own files have them.
  private(set) var lists = Set<Int>()
  /// Where the names of rows are, in a table that says nothing else about its columns.
  private var places: [String: Int] = [:]

  init() {}

  // From a file of comma-separated values.

  /// An export's first line has the names of its columns, that of the titles first.
  init(_ table: CSVTable, isExport: Bool, hasHeaderRow: Bool?, columnName: String) {
    prefersDecimalComma = table.separator == .semicolon
    let hasHeader = isExport || hasHeaderRow ?? Self.hasHeader(table)
    var names = hasHeader ? table.rows.first ?? [] : Array(repeating: "", count: table.width)
    names = names.enumerated().map { $1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(columnName) \($0 + 1)" : $1.trimmingCharacters(in: .whitespacesAndNewlines) }
    let title = isExport ? 0 : names.firstIndex { ["name", "title"].contains($0.lowercased()) } ?? 0
    if title < names.count { names.remove(at: title) }
    for name in names { add(HTMLTable.Column(name: name)) }
    // Spreadsheets end their files with lines of nothing but separators.
    rows = table.rows.dropFirst(hasHeader ? 1 : 0).filter { row in isExport || !row.allSatisfy { $0.allSatisfy(\.isWhitespace) } }.map { row in
      var cells = row
      let name = title < cells.count ? cells.remove(at: title) : ""
      return Row(title: name.trimmingCharacters(in: .whitespacesAndNewlines), cells: cells.map { ImportCell($0) })
    }
  }

  /// The first row holds names unless one of its cells is a value like those below it, or the same as another.
  private static func hasHeader(_ table: CSVTable) -> Bool {
    guard let first = table.rows.first, table.rows.count > 1 else { return true }
    let names = first.map(OptionList.key).filter { !$0.isEmpty }
    guard !names.isEmpty, Set(names).count == names.count else { return false }
    for (index, name) in first.enumerated() where !name.allSatisfy(\.isWhitespace) {
      let type = ColumnTypeGuesser.guess([name]).type
      guard type != .text, type != .checkbox || name.count > 1 else { continue }
      if ColumnTypeGuesser.guess(table.column(index, from: 1)).type == type { return false }
    }
    return true
  }

  // From a web page.

  /// `node` gives the page a title links to.
  init(_ table: HTMLTable, node: (ImportCell) -> Int?) {
    let title = Self.titleColumn(of: table, node: node)
    for (index, column) in table.columns.enumerated() where index != title { add(column) }
    rows = table.rows.map { cells in
      var cells = cells.map(ImportCell.init)
      let name = title < cells.count ? cells.remove(at: title) : Self.empty
      return Row(title: name.plain.trimmingCharacters(in: .whitespacesAndNewlines), cells: cells, node: node(name))
    }
  }

  private static func titleColumn(of table: HTMLTable, node: (ImportCell) -> Int?) -> Int {
    let untyped = table.columns.indices.filter { table.columns[$0].type == nil }
    return untyped.first { column in table.rows.contains { column < $0.count && node(ImportCell($0[column])) != nil } } ?? untyped.first ?? 0
  }

  // Joining what several files say.

  private mutating func add(_ column: HTMLTable.Column) {
    columns.append(column)
    let key = OptionList.key(column.name)
    if places[key] == nil { places[key] = columns.count - 1 }
  }

  /// Where a column of this name is, for which a new one is made if there is none. Files that each bring columns of their own could make a small export a giant table.
  private mutating func place(of column: HTMLTable.Column) throws(FolioError) -> Int {
    if let place = self.column(named: column.name) {
      if columns[place].type == nil { columns[place].type = column.type }
      return place
    }
    let count = (columns.count + 1) * rows.count
    guard count <= CSVReader.maximumCells else { throw FolioError.importTooLarge(count, CSVReader.maximumCells, "cells in one database") }
    add(column)
    for index in rows.indices { rows[index].cells.append(Self.empty) }
    return columns.count - 1
  }

  /// Puts a row's values from another file in place. What a web page says goes before the bare words of a table.
  mutating func fill(_ row: Int, _ values: [(column: HTMLTable.Column, cell: ImportCell)]) throws(FolioError) {
    for (column, cell) in values {
      let place = try place(of: column)
      if cell.entries != nil { lists.insert(place) }
      let known = rows[row].cells[place]
      if !cell.isEmpty, cell.rich != nil || known.isEmpty || (cell.entries != nil && known.plain == cell.plain) { rows[row].cells[place] = cell }
    }
  }

  /// Takes the types and values of the same database as pages show it, whose rows and columns may be fewer.
  mutating func merge(_ others: [ImportedTable]) throws(FolioError) {
    var others = others[...]
    if rows.isEmpty, columns.isEmpty, let first = others.popFirst() { self = first }
    var byNode = [Int: Int]()
    var byTitle = [String: [Int]]()
    var known = 0
    for other in others {
      while known < rows.count {
        if let node = rows[known].node { byNode[node] = known }
        byTitle[rows[known].title, default: []].append(known)
        known += 1
      }
      for column in other.columns { _ = try place(of: column) }
      for row in other.rows {
        if let found = row.node.flatMap({ byNode[$0] }) ?? byTitle[row.title].flatMap({ $0.count == 1 ? $0[0] : nil }) {
          if let node = row.node, rows[found].node == nil {
            rows[found].node = node
            byNode[node] = found
          }
          try fill(found, Array(zip(other.columns, row.cells)))
        } else if row.node != nil || byTitle[row.title] == nil {
          rows.append(Row(title: row.title, cells: Array(repeating: Self.empty, count: columns.count), node: row.node))
          try fill(rows.count - 1, Array(zip(other.columns, row.cells)))
        }
      }
    }
  }

  func column(named name: String) -> Int? { places[OptionList.key(name)] }
}
