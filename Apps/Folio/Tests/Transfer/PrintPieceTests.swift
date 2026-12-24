import CoreGraphics
import FolioCore
import ShadowDesignSystem
import ShadowTestSupport
import Testing

@testable import Folio

@Suite("Cutting pieces into sheets", TestTimeLimit.quick)
struct PrintPieceTests {
  @Test("should go on with a paragraph on the next sheet")
  func shouldCutAParagraph() {
    let sheets = PrintBench.sheets(PrintBench.text("a", lines: 7), height: 40)
    #expect(sheets == [["a1", "a2", "a3", "a4"], ["a5", "a6", "a7"]])
  }

  @Test("should leave neither the first nor the last line of a paragraph alone")
  func shouldKeepLinesTogether() {
    var stack = StackPiece()
    stack.add(PrintBench.text("a", lines: 3))
    stack.add(PrintBench.text("b", lines: 4))
    // One line of room is left, which is too little for two.
    #expect(PrintBench.sheets(stack, height: 40) == [["a1", "a2", "a3"], ["b1", "b2", "b3", "b4"]])
    // Four of five would leave one alone.
    #expect(PrintBench.sheets(PrintBench.text("c", lines: 5), height: 40) == [["c1", "c2", "c3"], ["c4", "c5"]])
    // Three lines cannot be cut at all.
    var other = StackPiece()
    other.add(PrintBench.text("a", lines: 2))
    other.add(PrintBench.text("b", lines: 3))
    #expect(PrintBench.sheets(other, height: 40) == [["a1", "a2"], ["b1", "b2", "b3"]])
  }

  @Test("should keep a heading with what follows it")
  func shouldKeepHeadings() {
    var stack = StackPiece()
    stack.add(PrintBench.text("a", lines: 3))
    stack.add(PrintBench.text("h", lines: 1), holds: true)
    stack.add(PrintBench.text("i", lines: 1), holds: true)
    stack.add(PrintBench.text("b", lines: 3))
    #expect(PrintBench.sheets(stack, height: 60) == [["a1", "a2", "a3"], ["h1", "i1", "b1", "b2", "b3"]])
  }

  @Test("should put headings that fill a sheet on it all the same")
  func shouldEndWhenNothingCanFollow() {
    var stack = StackPiece()
    for index in 1...9 { stack.add(PrintBench.text("h\(index).", lines: 1), holds: true) }
    let sheets = PrintBench.sheets(stack, height: 40)
    #expect(sheets.flatMap { $0 } == (1...9).map { "h\($0).1" })
    #expect(sheets.allSatisfy { !$0.isEmpty })
  }

  @Test("should leave out the room above what begins a sheet")
  func shouldDropGapsAtTheTop() throws {
    var stack = StackPiece()
    stack.add(PrintBench.text("a", lines: 4))
    stack.add(PrintBench.text("b", lines: 2), gap: 25)
    let sheets = PrintLayout.cut(stack, into: 60)
    #expect(sheets.count == 2)
    #expect(try #require(sheets.last?.first).frame.minY == 0)
  }

  @Test("should draw a box again on every sheet it goes on to")
  func shouldGoOnWithBoxes() {
    let ground = SheetMark(.ground(PrintInk(.surfaceWell), radius: 4), CGRect(x: 0, y: 0, width: 100, height: 0))
    let sheets = PrintLayout.cut(FramedPiece(grounds: [ground], padding: 5, piece: PrintBench.text("a", lines: 8)), into: 60)
    #expect(sheets.map(PrintBench.lines) == [["a1", "a2", "a3", "a4", "a5"], ["a6", "a7", "a8"]])
    let boxes = sheets.map { marks in marks.first { if case .ground = $0.shape { true } else { false } }?.frame.height }
    #expect(boxes == [60, 40])
  }

  @Test("should not cut a small box that fits on the next sheet")
  func shouldKeepSmallBoxes() {
    var stack = StackPiece()
    stack.add(PrintBench.text("a", lines: 8))
    stack.add(FramedPiece(grounds: [], padding: 0, piece: PrintBench.text("b", lines: 4)))
    let sheets = PrintLayout.cut(stack, into: 140).map(PrintBench.lines)
    #expect(sheets == [(1...8).map { "a\($0)" } + (1...4).map { "b\($0)" }])
    let split = PrintLayout.cut(stack, into: 100).map(PrintBench.lines)
    #expect(split == [(1...8).map { "a\($0)" } + ["b1", "b2"], ["b3", "b4"]])
    var small = StackPiece()
    small.add(PrintBench.text("a", lines: 17))
    small.add(FramedPiece(grounds: [], padding: 0, piece: PrintBench.text("b", lines: 4)))
    #expect(PrintLayout.cut(small, into: 200).map(PrintBench.lines).last == ["b1", "b2", "b3", "b4"])
  }

  @Test("should show a sign beside the first lines only")
  func shouldShowASignOnce() {
    let sign = SheetMark(.bullet(level: 0, PrintInk(.textPrimary)), CGRect(x: 0, y: 3, width: 4, height: 4))
    let sheets = PrintLayout.cut(AsidePiece(marks: [sign], piece: PrintBench.text("a", lines: 6)), into: 30)
    let signs = sheets.map { $0.filter { $0.shape == sign.shape }.count }
    #expect(signs == [1, 0])
  }

  @Test("should go on with each column by itself")
  func shouldGoOnWithColumns() {
    let columns = ColumnsPiece(columns: [PrintBench.text("a", lines: 9), PrintBench.text("b", lines: 3), PrintBench.text("c", lines: 6)])
    let sheets = PrintBench.sheets(columns, height: 50)
    #expect(sheets == [["a1", "a2", "a3", "a4", "a5", "b1", "b2", "b3", "c1", "c2", "c3", "c4"], ["a6", "a7", "a8", "a9", "c5", "c6"]])
  }

  @Test("should repeat the heading of a table and never cut a row that fits on a sheet")
  func shouldRepeatTableHeadings() throws {
    let sheets = PrintLayout.cut(table(rows: [1, 1, 3, 1, 2]), into: 60)
    #expect(sheets.map(PrintBench.lines) == [["h1", "r1.1", "r2.1", "r3.1", "r3.2", "r3.3"], ["h1", "r4.1", "r5.1", "r5.2"]])
  }

  @Test("should cut a row that is taller than a sheet by its lines")
  func shouldCutTallRows() {
    let sheets = PrintLayout.cut(table(rows: [12, 1]), into: 60).map(PrintBench.lines)
    #expect(sheets.allSatisfy { $0.first == "h1" })
    #expect(sheets.flatMap { $0.dropFirst() } == (1...12).map { "r1.\($0)" } + ["r2.1"])
  }

  @Test("should lose no line and pass no edge, whatever is on the page")
  func shouldLoseNothing() {
    var random = SeededGenerator(seed: 20)
    for round in 0..<300 {
      let height = CGFloat(Int.random(in: 10...30, using: &random) * 10)
      var names = 0
      let piece = piece(depth: 3, &names, &random)
      let whole = PrintBench.lines(piece.cut(SheetCut(room: .infinity))?.marks ?? [])
      let sheets = PrintLayout.cut(piece, into: height)
      #expect(sheets.flatMap(PrintBench.lines).filter { !$0.hasPrefix("h") }.sorted() == whole.filter { !$0.hasPrefix("h") }.sorted(), "round \(round)")
      let edges = sheets.allSatisfy { PrintBench.bottom($0) <= height + 0.1 }
      #expect(edges, "round \(round)")
    }
  }

  private func table(rows: [Int]) -> TablePiece {
    let grid = PrintGrid(columns: [.init(x: 0, width: 400)], padding: .zero, hasHeaderColumn: false)
    let made = rows.enumerated().map { PrintRow([PrintBench.text("r\($0.offset + 1).", lines: $0.element)], padding: 0) }
    return TablePiece(grid: grid, header: PrintRow([PrintBench.text("h", lines: 1)], padding: 0), rows: made[...])
  }

  private func piece(depth: Int, _ names: inout Int, _ random: inout SeededGenerator) -> any PrintPiece {
    names += 1
    let name = "n\(names)."
    switch Int.random(in: 0..<(depth > 0 ? 8 : 2), using: &random) {
    case 0: return PrintBench.text(name, lines: Int.random(in: 1...12, using: &random))
    case 1: return SolidPiece(marks: [], height: CGFloat(Int.random(in: 0...20, using: &random)))
    case 2, 3, 4:
      var stack = StackPiece()
      for _ in 0..<Int.random(in: 0...6, using: &random) {
        stack.add(piece(depth: depth - 1, &names, &random), gap: CGFloat(Int.random(in: 0...12, using: &random)), holds: Bool.random(using: &random))
      }
      return stack
    case 5: return FramedPiece(grounds: [], padding: CGFloat(Int.random(in: 0...6, using: &random)), piece: piece(depth: depth - 1, &names, &random))
    case 6: return ColumnsPiece(columns: (0..<Int.random(in: 1...3, using: &random)).map { _ in piece(depth: depth - 1, &names, &random) })
    default:
      let grid = PrintGrid(columns: [.init(x: 0, width: 200), .init(x: 200, width: 200)], padding: .zero, hasHeaderColumn: true)
      let rows = (0..<Int.random(in: 0...5, using: &random)).map { row in
        PrintRow([PrintBench.text("\(name)\(row).", lines: Int.random(in: 1...9, using: &random)), nil], padding: 2)
      }
      return TablePiece(grid: grid, header: Bool.random(using: &random) ? PrintRow([PrintBench.text("h", lines: 1), nil], padding: 2) : nil, rows: rows[...])
    }
  }
}
