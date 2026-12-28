import CoreGraphics
import FolioCore
import SwiftUI
import Testing

@testable import Folio

@Suite("The table's grid", TestTimeLimit.quick)
struct GridTests {
  /// Four fields of a real database, the title first, and the columns they make.
  private static func grid() async throws -> (columns: GridColumns, fields: [DatabaseField]) {
    let fields = Array(try await LayoutBench(.table).snapshot().fields.prefix(4))
    let widths = Dictionary(uniqueKeysWithValues: zip(fields.map(\.key), [200, 100, 150, 50]))
    try #require(fields.count == 4 && fields[0].key == .title)
    return (GridColumns(fields, widths: widths, viewport: 500, gutter: 40, trailing: 30), fields)
  }

  @Test("should lay columns beside each other after the handles")
  func shouldPlaceColumns() async throws {
    let (columns, fields) = try await Self.grid()
    #expect(columns.columns.map(\.start) == [40, 240, 340, 490] && columns.pinned == 240 && columns.width == 570)
    let title = [fields[0]]
    #expect(GridColumns(title, widths: [.title: 400], viewport: 320, share: 0.5).pinned == 160)
    #expect(GridColumns(title, widths: [.title: 400], viewport: 100, share: 0.5).pinned == GridColumns.leastPinned)
    #expect(GridColumns([], viewport: 320, gutter: 40).width == 40)
    let scaled = GridColumns(fields, widths: [.title: 101], scale: 1.25, viewport: 2000)
    #expect(zip(scaled.columns, scaled.columns.dropFirst()).allSatisfy { $0.end == $1.start } && scaled.columns[0].width == 126)
  }

  @Test("should draw the columns that show and one more on either side")
  func shouldWindowColumns() async throws {
    let (columns, fields) = try await Self.grid()
    #expect(columns.window(offset: 0, viewport: 300) == 1..<3)
    #expect(columns.window(offset: 0, viewport: 600) == 1..<4)
    #expect(columns.window(offset: 260, viewport: 300) == 2..<4)
    #expect(columns.lead(before: 1..<3) == 0 && columns.lead(before: 2..<4) == 100)
    #expect(GridColumns([fields[0]], viewport: 300).window(offset: 0, viewport: 300).isEmpty)
  }

  @Test("should find the column under a point, with the first one over the rest")
  func shouldFindColumns() async throws {
    let (columns, _) = try await Self.grid()
    #expect(columns.index(at: 100, offset: 0) == 0 && columns.index(at: 250, offset: 0) == 1 && columns.index(at: 5000, offset: 0) == 3)
    #expect(columns.index(at: 350, offset: 200) == 0 && columns.index(at: 450, offset: 200) == 2)
  }

  @Test("should put a dragged column between two others, and nowhere when it would stay")
  func shouldInsertColumns() async throws {
    let (columns, fields) = try await Self.grid()
    let keys = fields.map(\.key)
    #expect([60, 200, 320, 900].map { columns.insertion(at: $0, offset: 0) } == [0, 1, 2, 4])
    #expect(columns.spot(for: keys[2], at: 0) == .before(keys[0]) && columns.spot(for: keys[0], at: 4) == .after(keys[3]) && columns.spot(for: keys[3], at: 2) == .before(keys[2]))
    #expect(columns.spot(for: keys[2], at: 2) == nil && columns.spot(for: keys[2], at: 3) == nil)
    #expect(columns.position(of: 0, offset: 10) == 50 && columns.position(of: 2, offset: 0) == 340)
    #expect(columns.position(of: 1, offset: 100) == 340 && columns.position(of: 4, offset: 0) == 540)
  }

  @Test("should keep dragged widths within what a view stores")
  func shouldLimitWidths() async throws {
    let field = try await Self.grid().fields[0]
    #expect(GridColumns.width(field, draggedTo: 240, scale: 1.2) == 200)
    #expect(GridColumns.width(field, draggedTo: -5, scale: 1) == ViewDefaults.widths.lowerBound)
    #expect(GridColumns.width(field, draggedTo: 99_999, scale: 1) == ViewDefaults.widths.upperBound)
  }

  @Test("should walk through the cells of all groups that are open")
  func shouldMapCells() async throws {
    let bench = try await LayoutBench(.table)
    let one = try await bench.add("One", option: 0)
    let two = try await bench.add("Two", option: 0)
    let three = try await bench.add("Three", option: 1)
    let snapshot = try await bench.snapshot { $0.grouping = GroupingRule(.property(bench.priority)) }
    let (low, high) = (RowGroup.Key.option(bench.priorities[0]), RowGroup.Key.option(bench.priorities[1]))
    let fields = Array(snapshot.fields.map(\.key).prefix(2))
    let map = GridMap(rows: snapshot.rows, groups: snapshot.groups, fields: fields)
    #expect(map.places.filter { $0.group == low || $0.group == high } == [RowPlace(row: one, group: low), RowPlace(row: two, group: low), RowPlace(row: three, group: high)])
    let place = CellPlace(row: one, field: .title, group: low)
    #expect(map.moved(place, rows: 1) == CellPlace(row: two, field: .title, group: low) && map.moved(place, rows: 1000, columns: 1000)?.row == three)
    #expect(map.next(CellPlace(row: two, field: fields[1], group: low), by: 1) == CellPlace(row: three, field: .title, group: high))
    #expect(map.next(try #require(map.first), by: -1) == nil)
    let block = try #require(map.block(GridSelection(CellPlace(row: three, field: fields[1], group: high), to: place)))
    #expect(map.rows(in: block) == [one, two, three] && map.fields(in: block) == fields && !block.isSingle)
    #expect(map.rows(from: RowPlace(row: three, group: high), to: RowPlace(row: two, group: low)) == [two, three])

    let folded = GridMap(rows: snapshot.rows, groups: snapshot.groups, folded: [low], fields: fields)
    #expect(folded.position(of: place) == nil && folded.line(of: .group(low)) != nil && folded.line(of: .adder(low)) == nil)
    #expect(folded.moved(place, rows: 1) == folded.first)

    let line = try #require(map.line(of: .row(RowPlace(row: two, group: low))))
    let lower = try #require(GridInsertion(on: map.items[line], isLowerHalf: true, arranges: true))
    #expect(lower.group == low && lower.spot == .after(two) && lower.isBelow)
    let sorted = try #require(GridInsertion(on: map.items[line], isLowerHalf: true, arranges: false))
    #expect(sorted.group == low && sorted.spot == nil && sorted.line == nil)
    let heading = try #require(map.line(of: .group(low)))
    #expect(GridInsertion(on: map.items[heading], isLowerHalf: false, arranges: true)?.spot == .before(one))
    let adder = try #require(map.line(of: .adder(high)))
    #expect(GridInsertion(on: map.items[adder], isLowerHalf: true, arranges: true)?.spot == .last)
  }

  @Test("should expect a new row below the rows before it, not where the line it pushed down still was")
  @MainActor
  func shouldPlaceNewRows() async throws {
    let bench = try await LayoutBench(.table)
    for title in ["One", "Two", "Three"] { _ = try await bench.add(title) }
    let state = GridState()
    let height = state.rowHeight
    let before = state.map(try await bench.snapshot(), [])
    for line in [0, 1, 3] { state.frames.set(CGRect(x: 0, y: height * CGFloat(line + 1), width: 100, height: height), for: before.items[line].id) }
    let row = GridLine.ID.row(RowPlace(row: try await bench.add("Four"), group: nil))
    let after = state.map(try await bench.snapshot(), [])
    #expect(after.line(of: row) == 3 && state.frame(of: row, 3).minY == height * 4)
  }

  @Test("should expect a row above all that is loaded as far up as there are lines between")
  @MainActor
  func shouldPlaceRowsAbove() async throws {
    let bench = try await LayoutBench(.table)
    for title in ["One", "Two", "Three"] { _ = try await bench.add(title) }
    let state = GridState()
    let map = state.map(try await bench.snapshot(), [])
    state.frames.set(CGRect(x: 0, y: 400, width: 100, height: 60), for: map.items[2].id)
    state.frames.set(CGRect(x: 0, y: 460, width: 100, height: 60), for: map.items[3].id)
    #expect(state.frame(of: map.items[0].id, 0).minY == 400 - 2 * state.rowHeight)
  }

  @Test("should step with the arrows the way the owner reads")
  func shouldStep() {
    #expect(GridStep(.rightArrow, isCommand: false, isReversed: false, page: 9)?.columns == 1 && GridStep(.rightArrow, isCommand: false, isReversed: true, page: 9)?.columns == -1)
    #expect(GridStep(.downArrow, isCommand: false, isReversed: true, page: 9)?.rows == 1 && GridStep(.pageUp, isCommand: false, isReversed: false, page: 9)?.rows == -9)
    #expect((GridStep(.downArrow, isCommand: true, isReversed: false, page: 9)?.rows ?? 0) > 100_000 && GridStep(.return, isCommand: false, isReversed: false, page: 9) == nil)
  }

  @Test("should take letters for typing and leave commands and arrows alone")
  func shouldTellTyping() {
    #expect(GridKey.typed("a", []) == "a" && GridKey.typed("É", .shift) == "É" && GridKey.typed("ø", .option) == "ø")
    #expect(
      GridKey.typed("c", .command) == nil && GridKey.typed("\u{F700}", []) == nil && GridKey.typed("\t", []) == nil && GridKey.typed(" ", []) == nil && GridKey.typed("", []) == nil
    )
    #expect(GridKey.isDelete("\u{7F}") && GridKey.isDelete("\u{F728}") && !GridKey.isDelete("d"))
  }
}
