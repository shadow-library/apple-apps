import CoreGraphics
import ShadowDesignSystem

/// Where the columns of a table stand and what is drawn between them.
nonisolated struct PrintGrid: Sendable {
  struct Column: Sendable {
    /// Which of the table's columns it is.
    var index = 0
    let x: CGFloat
    let width: CGFloat
  }

  /// In the order of the table, wherever they stand across the sheet.
  let columns: [Column]
  let padding: CGSize
  let hasHeaderColumn: Bool

  var frame: CGRect {
    let left = columns.map(\.x).min() ?? 0
    return CGRect(x: left, y: 0, width: (columns.map { $0.x + $0.width }.max() ?? left) - left, height: 0)
  }
}

nonisolated struct PrintRow: Sendable {
  /// One for each column; nil where there are no words, or none are left to go on with.
  let cells: [TextPiece?]
  let padding: CGFloat
  let height: CGFloat

  /// `least` is the height of a row without words.
  init(_ cells: [TextPiece?], padding: CGFloat, least: CGFloat = 0) {
    self.cells = cells
    self.padding = padding
    height = max(cells.compactMap { $0?.height }.max() ?? 0, least) + padding * 2
  }

  func marks(at y: CGFloat) -> [SheetMark] { cells.flatMap { $0?.marks ?? [] }.map { $0.moved(down: y + padding) } }

  /// The lines of every cell that there is room for.
  func parted(in room: CGFloat, isForced: Bool) -> (row: PrintRow, rest: PrintRow?)? {
    let parts = cells.map { $0?.parted(in: room - padding * 2, isForced: isForced) }
    guard parts.contains(where: { $0 != nil }) else { return nil }
    let rests = zip(cells, parts).map { cell, part in part == nil ? cell : part?.rest }
    return (PrintRow(parts.map { $0?.taken }, padding: padding), rests.contains { $0 != nil } ? PrintRow(rests, padding: padding) : nil)
  }
}

/// Rows below a heading that comes again on every sheet. A row stays in one piece unless it is a tall one.
nonisolated struct TablePiece: PrintPiece {
  let grid: PrintGrid
  let header: PrintRow?
  let rows: ArraySlice<PrintRow>

  var height: CGFloat { (header?.height ?? 0) + rows.reduce(0) { $0 + $1.height } }

  func cut(_ cut: SheetCut) -> SheetPart? {
    var marks: [SheetMark] = []
    var y: CGFloat = 0
    if let header {
      guard cut.fits(header.height) || cut.isForced else { return nil }
      marks += drawn(header, at: 0, isHeader: true)
      y = header.height
    }
    for index in rows.indices {
      let row = rows[index]
      let room = SheetCut(room: cut.room - y)
      let isAlone = index == rows.startIndex && cut.isForced
      let parted = room.fits(row.height) || (row.height <= cut.whole && !isAlone) ? nil : row.parted(in: room.room, isForced: isAlone)
      guard let parted else {
        if room.fits(row.height) || isAlone {
          marks += drawn(row, at: y, isHeader: false)
          y += row.height
          continue
        }
        guard index > rows.startIndex else { return nil }
        return SheetPart(marks: framed(marks, height: y), height: y, rest: TablePiece(grid: grid, header: header, rows: rows[index...]))
      }
      marks += drawn(parted.row, at: y, isHeader: false)
      y += parted.row.height
      let rest = (parted.rest.map { [$0] } ?? []) + rows[(index + 1)...]
      return SheetPart(marks: framed(marks, height: y), height: y, rest: rest.isEmpty ? nil : TablePiece(grid: grid, header: header, rows: rest[...]))
    }
    return SheetPart(marks: framed(marks, height: y), height: y)
  }

  private static let rule: CGFloat = 0.5

  private func drawn(_ row: PrintRow, at y: CGFloat, isHeader: Bool) -> [SheetMark] {
    let frame = CGRect(x: grid.frame.minX, y: y, width: grid.frame.width, height: row.height)
    var marks: [SheetMark] = []
    if isHeader {
      marks.append(SheetMark(.ground(PrintInk(.surfaceWell), radius: 0), frame))
    } else if grid.hasHeaderColumn, let first = grid.columns.first {
      marks.append(SheetMark(.ground(PrintInk(.surfaceWell), radius: 0), CGRect(x: first.x, y: y, width: first.width, height: row.height)))
    }
    marks.append(SheetMark(.ground(PrintInk(.borderDefault), radius: 0), CGRect(x: frame.minX, y: frame.maxY - Self.rule, width: frame.width, height: Self.rule)))
    return marks + row.marks(at: y)
  }

  /// The lines at the top, at the sides and between the columns.
  private func framed(_ marks: [SheetMark], height: CGFloat) -> [SheetMark] {
    let ink = SheetMark.Shape.ground(PrintInk(.borderDefault), radius: 0)
    let frame = grid.frame
    let sides = Set(grid.columns.flatMap { [$0.x, $0.x + $0.width] }.map { ($0 * 100).rounded() / 100 }).sorted()
    let lines = sides.map { SheetMark(ink, CGRect(x: min($0, frame.maxX - Self.rule), y: 0, width: Self.rule, height: height)) }
    return marks + [SheetMark(ink, CGRect(x: frame.minX, y: 0, width: frame.width, height: Self.rule))] + lines
  }
}
