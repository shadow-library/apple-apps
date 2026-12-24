struct HTMLCellDraft {
  var branches = [BlockBranch]()
  var options = [HTMLCell.Option]()
  var isChecked: Bool?
  /// What a Notion export's icon says the column holds.
  var typeName: String?
  var holdsTable = false
  let isHeader: Bool
  /// The header of its row and of no column.
  let isRowHeader: Bool
  let isInHead: Bool
  let width: Int
  let height: Int

  init(_ tag: HTMLTagToken, isInHead: Bool) {
    isHeader = tag.tag == .th
    isRowHeader = tag["scope"]?.lowercased().hasPrefix("row") ?? false
    self.isInHead = isInHead
    width = max(tag["colspan"].flatMap { Int($0) } ?? 1, 1)
    height = min(max(tag["rowspan"].flatMap { Int($0) } ?? 1, 1), 65_534)
  }
}

/// A table while its cells are read. Cells that reach over several columns or rows leave the places they cover empty.
struct HTMLTableDraft {
  /// Wider than this a table only gets by its real cells, so that a few characters cannot ask for a million columns.
  private static let widestSpan = 200
  /// How many cells the rows of a database are filled up to when they are not all as long.
  private static let filledCells = 1_000_000

  let role: HTMLTable.Role?
  let isLayout: Bool
  /// Said to hold rows and columns, however few.
  let isSimple: Bool
  var title: RichText?
  var caption = RichText.empty
  var isInHead = false
  private(set) var rows = [[HTMLCellDraft]]()
  private var rowTypes = [String?]()
  private var hasOpenRow = false

  init(_ tag: HTMLTagToken, role: HTMLTable.Role?, title: RichText?) {
    self.role = role
    isLayout = tag["role"] == "presentation" || tag["role"] == "none"
    isSimple = tag.has("simple-table")
    self.title = title
  }

  /// Many pages place their parts in a table; what is in such a table are the page's own blocks.
  var isForLayout: Bool { role == nil && !isSimple && (isLayout || rows.joined().contains(where: \.holdsTable) || rows.reduce(0) { $0 + $1.count } <= 1) }

  mutating func startRow(_ tag: HTMLTagToken) {
    rows.append([])
    rowTypes.append(tag.classes.first { $0.hasPrefix("property-row-") }.map { String($0.dropFirst(13)) })
    hasOpenRow = true
  }

  mutating func add(_ cell: HTMLCellDraft) {
    if !hasOpenRow {
      rows.append([])
      rowTypes.append(nil)
      hasOpenRow = true
    }
    rows[rows.count - 1].append(cell)
  }

  mutating func endRow() { hasOpenRow = false }

  func made(with maker: BlockMaker) -> (block: BlockBranch?, data: HTMLTable?, attachments: [Block]) {
    if role == .properties { return (nil, properties, []) }
    var rows = rows.filter { !$0.isEmpty }
    // A table written as Markdown cannot be without a header, so one without anything in it says that there is none.
    if rows.count > 1, role == nil, !isSimple, rows[0].allSatisfy({ $0.isInHead && $0.branches.isEmpty }) { rows.removeFirst() }
    guard let first = rows.first else { return (nil, nil, []) }
    let hasHeaderRow = first.allSatisfy(\.isInHead) || (rows.count > 1 && first.allSatisfy { $0.isHeader && !$0.isRowHeader })
    let body = hasHeaderRow ? rows.dropFirst() : rows[...]
    let hasHeaderColumn = !body.isEmpty && body.allSatisfy { $0.first?.isHeader ?? false }
    var attachments = [Block]()
    var placed = [[(column: Int, text: RichText)]]()
    var positions = [[Int]]()
    var width = 0
    var covered = [Int]()
    for row in rows {
      var cells = [(column: Int, text: RichText)]()
      var position = [Int]()
      var column = 0
      func skipCovered() {
        while column < covered.count, covered[column] > 0 {
          covered[column] -= 1
          column += 1
        }
      }
      for cell in row {
        skipCovered()
        let (text, blocks) = HTMLBuilder.flattened(cell.branches)
        attachments += blocks
        if !text.isEmpty { cells.append((column, text)) }
        position.append(column)
        let span = column + cell.width <= Self.widestSpan ? cell.width : 1
        if cell.height > 1, column + span <= Self.widestSpan {
          if covered.count < column + span { covered += [Int](repeating: 0, count: column + span - covered.count) }
          for index in column..<column + span { covered[index] = cell.height - 1 }
        }
        column += span
      }
      skipCovered()
      while column < covered.count {
        if covered[column] > 0 { covered[column] -= 1 }
        column += 1
      }
      width = max(width, cells.last.map { $0.column + 1 } ?? 0, min(column, max(width, row.reduce(0) { $0 + min($1.width, Self.widestSpan) })))
      placed.append(cells)
      positions.append(position)
    }
    var table = maker.table(placed, width: width, hasHeaderRow: hasHeaderRow, hasHeaderColumn: hasHeaderColumn)
    table.block.attributes.caption = caption
    let data = role == .collection ? collection(rows, positions, hasHeaderRow: hasHeaderRow, block: table.block.id) : nil
    return (table, data, attachments)
  }

  private func collection(_ rows: [[HTMLCellDraft]], _ positions: [[Int]], hasHeaderRow: Bool, block: BlockID) -> HTMLTable {
    let written = rows.reduce(0) { $0 + $1.count }
    let width = min(positions.reduce(0) { max($0, ($1.last ?? -1) + 1) }, max(Self.filledCells, written) / rows.count)
    var columns = [HTMLTable.Column](repeating: HTMLTable.Column(name: ""), count: width)
    if hasHeaderRow {
      for (cell, column) in zip(rows[0], positions[0]) where column < width {
        columns[column] = HTMLTable.Column(name: Self.cell(cell).text.plain, type: cell.typeName.flatMap(Self.type(named:)))
      }
    }
    let body = zip(rows, positions).dropFirst(hasHeaderRow ? 1 : 0).map { row, places in
      var cells = [HTMLCell](repeating: HTMLCell(), count: width)
      for (cell, column) in zip(row, places) where column < width { cells[column] = Self.cell(cell) }
      return cells
    }
    return HTMLTable(role: .collection, title: title.flatMap { $0.isBlank ? nil : $0.plain }, block: block, columns: columns, rows: body)
  }

  private var properties: HTMLTable {
    var columns = [HTMLTable.Column]()
    var values = [HTMLCell]()
    for (row, type) in zip(rows, rowTypes) {
      guard let name = row.first else { continue }
      columns.append(HTMLTable.Column(name: Self.cell(name).text.plain, type: (type ?? name.typeName).flatMap(Self.type(named:))))
      values.append(row.count > 1 ? Self.cell(row[1]) : HTMLCell())
    }
    return HTMLTable(role: .properties, columns: columns, rows: [values])
  }

  private static func cell(_ draft: HTMLCellDraft) -> HTMLCell {
    let (text, blocks) = HTMLBuilder.flattened(draft.branches)
    return HTMLCell(text: text, options: draft.options, files: blocks.compactMap(\.attributes.file), isChecked: draft.isChecked)
  }

  /// Notion writes the type of a property in a class: `typesMultipleSelect` on an icon, `property-row-multi_select` on a row.
  static func type(named name: String) -> PropertyType? {
    switch name.lowercased().filter(\.isLetter) {
    case "text", "richtext": .text
    case "number": .number
    case "select": .select
    case "multiselect", "multipleselect": .multiSelect
    case "status": .status
    case "date": .date
    case "checkbox": .checkbox
    case "url": .url
    case "email": .email
    case "phonenumber", "phone": .phone
    case "file", "files": .files
    case "relation": .relation
    case "rollup": .rollup
    case "formula": .formula
    case "createdtime", "createdat": .createdTime
    case "lasteditedtime", "editedtime": .editedTime
    default: nil
    }
  }
}

extension HTMLBuilder {
  /// Blocks as one text, a line for each, as a table's cell or a caption holds them; pictures and files are given back beside it.
  static func flattened(_ branches: [BlockBranch]) -> (text: RichText, blocks: [Block]) {
    if branches.count == 1, branches[0].children.isEmpty, branches[0].block.type == .paragraph { return (branches[0].block.text, []) }
    var lines = [RichText]()
    var blocks = [Block]()
    var stack = Array(branches.reversed())
    var number = 0
    while let branch = stack.popLast() {
      let block = branch.block
      number = block.type == .numbered ? number + 1 : 0
      switch block.type.known {
      case .image, .file: blocks.append(block)
      case .bulleted, .toggle: lines.append("• " + block.text)
      case .numbered: lines.append(RichText("\(number). ") + block.text)
      case .todo: lines.append((block.isChecked ? "☑ " : "☐ ") + block.text)
      case .bookmark: if let url = block.attributes.url { lines.append(RichText(block.attributes.linkTitle ?? url, InlineStyle(target: .url(url)))) }
      case .pageLink: if let page = block.attributes.page { lines.append(RichText("↗", InlineStyle(target: .page(page)))) }
      case .tableRow:
        let cells = block.attributes.cells
        lines.append(
          cells.keys.sorted { ($0.count, $0) < ($1.count, $1) }.enumerated().reduce(RichText.empty) { $0 + ($1.offset > 0 ? " | " : "") + (cells[$1.element] ?? .empty) })
      case .divider, .table, .columns, .column, .databaseView, .synced, .conditional, .contents, nil: break
      default: lines.append(block.text)
      }
      stack.append(contentsOf: branch.children.reversed())
    }
    return (joined(lines), blocks)
  }

  static func joined(_ lines: [RichText]) -> RichText { RichText(lines.enumerated().flatMap { ($0.offset > 0 ? [InlineSpan("\n")] : []) + $0.element.spans }) }
}
