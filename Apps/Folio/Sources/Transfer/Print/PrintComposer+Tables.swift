import CoreGraphics
import FolioCore
import ShadowDesignSystem

nonisolated extension PrintComposer {
  /// How many rows are looked at to see how wide a column wants to be.
  private static var samples: Int { 60 }

  func table(_ table: PrintTable, in room: Room, _ type: PrintType) -> any PrintPiece {
    guard !table.columns.isEmpty else { return captioned(SolidPiece(marks: [], height: 0), table.caption, in: room, type) }
    let padding = CGSize(width: type.size * 0.5, height: type.size * 0.36)
    let wishes = table.columns.indices.map { wish(of: $0, in: table, type) + padding.width * 2 }
    let enough = type.size * 6
    let scale = PrintColumnWidths.scale(wishes, enough: enough, in: room.width)
    let isRight = table.header.map { isRightToLeft($0.map(\.plain).joined()) } ?? table.rows.first.map { isRightToLeft($0.map(\.plain).joined()) } ?? isMirrored
    var stack = StackPiece()
    let bands = PrintColumnWidths.bands(wishes, enough: enough, in: room.width)
    for (index, band) in bands.enumerated() {
      let isLast = index == bands.count - 1
      let widths = PrintColumnWidths.fitting(band.map { wishes[$0] }, isOpen: band.map { table.columns[$0].width == nil }, in: room.width)
      var x = isRight ? room.x + room.width : room.x
      let columns = zip(band, widths).map { column, width in
        if isRight { x -= width }
        defer { if !isRight { x += width } }
        return PrintGrid.Column(index: column, x: x, width: width)
      }
      let grid = PrintGrid(columns: columns, padding: padding, hasHeaderColumn: table.hasHeaderColumn)
      stack.add(piece(of: table, in: grid, type, scale: scale), gap: type.size, holds: isLast && (table.note != nil || !table.caption.isEmpty))
    }
    if let note = table.note { stack.add(text(note, type.caption, in: room), gap: 4, holds: !table.caption.isEmpty) }
    if !table.caption.isEmpty { stack.add(text(table.caption, type.caption, in: room), gap: 4) }
    return stack
  }

  /// The rows of a table with the columns that the grid has.
  private func piece(of table: PrintTable, in grid: PrintGrid, _ type: PrintType, scale: CGFloat) -> TablePiece {
    let header = table.header.map { row($0, of: table, in: grid, type, scale: scale, isHeader: true) }
    var rows: [PrintRow] = []
    // A document that nobody waits for any longer is thrown away.
    for cells in table.rows where !Task.isCancelled { rows.append(row(cells, of: table, in: grid, type, scale: scale, isHeader: false)) }
    // A heading that fills half a sheet stands once, as the first row.
    let isRepeated = header.map { $0.height < size.height * 0.35 } ?? false
    if !isRepeated, let header { rows.insert(header, at: 0) }
    return TablePiece(grid: grid, header: isRepeated ? header : nil, rows: rows[...])
  }

  private func row(_ cells: [PrintText], of table: PrintTable, in grid: PrintGrid, _ type: PrintType, scale: CGFloat, isHeader: Bool) -> PrintRow {
    let pieces: [TextPiece?] = grid.columns.map { column in
      guard cells.indices.contains(column.index), !cells[column.index].isEmpty else { return nil }
      let isNamed = isHeader || (table.hasHeaderColumn && column.index == 0)
      let look = type.cell(isHeader: isNamed, isNumber: table.columns[column.index].isNumber, scale: scale)
      return text(cells[column.index], look, in: Room(x: column.x + grid.padding.width, width: max(column.width - grid.padding.width * 2, 1)))
    }
    return PrintRow(pieces, padding: grid.padding.height, least: type.cell(isHeader: false, isNumber: false, scale: scale).face.size * 1.2)
  }

  /// The room the words of a column would like: the width the owner gave it, or that of its longest words.
  private func wish(of column: Int, in table: PrintTable, _ type: PrintType) -> CGFloat {
    // Words on the screen have 16 points.
    if let width = table.columns[column].width { return CGFloat(width) * type.size / 16 }
    let look = type.cell(isHeader: false, isNumber: table.columns[column].isNumber, scale: 1)
    var widest: CGFloat = 0
    let limit = type.size * 22
    func consider(_ words: PrintText, isHeader: Bool) {
      guard widest < limit, !words.isEmpty else { return }
      var look = look
      if isHeader { look.face.weight = .semibold }
      let lines = measure.lines(of: PrintParagraph(words.spans.map(look.run), face: look.face), in: .infinity)
      widest = max(widest, lines.map(\.width).max() ?? 0)
    }
    if let header = table.header, header.indices.contains(column) { consider(header[column], isHeader: true) }
    for row in table.rows.prefix(Self.samples) where row.indices.contains(column) { consider(row[column], isHeader: table.hasHeaderColumn && column == 0) }
    return min(max(widest + 1, type.size * 2.5), limit)
  }
}
