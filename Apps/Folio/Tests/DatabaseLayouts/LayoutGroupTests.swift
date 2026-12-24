import FolioCore
import Testing

@testable import Folio

@Suite("Groups of a layout", TestTimeLimit.quick)
struct LayoutGroupTests {
  private static func grouped() async throws -> (bench: LayoutBench, rows: [PageID], groups: [RowGroup]) {
    let bench = try await LayoutBench(.board)
    var rows = [PageID]()
    for (title, option) in [("A", 0), ("B", 1), ("C", nil)] as [(String, Int?)] { rows.append(try await bench.add(title, option: option)) }
    let groups = try await bench.snapshot { $0.grouping = GroupingRule(.property(bench.priority)) }.groups
    return (bench, rows, groups)
  }

  @Test("should let each of several rows leave the group it is in")
  func shouldFindWhereRowsComeFrom() async throws {
    let (bench, rows, groups) = try await Self.grouped()
    let (low, high) = (RowGroup.Key.option(bench.priorities[0]), RowGroup.Key.option(bench.priorities[1]))
    #expect(RowSources.groups(of: rows, takenFrom: low, to: high, in: groups) == [rows[0]: low, rows[1]: high, rows[2]: .none])
    #expect(RowSources.groups(of: [rows[2]], takenFrom: nil, to: low, in: groups) == [rows[2]: .none])
  }

  @Test("should prefer the group a row was taken from, then the one it goes to")
  func shouldPreferTheGroupUnderThePointer() async throws {
    let bench = try await LayoutBench(.board)
    let labels = try await bench.writes.addProperty(PropertyDraft("Labels", .multiSelect, options: [OptionDraft("A"), OptionDraft("B"), OptionDraft("C")]), to: bench.database)
    let options = try await bench.workspace.read { try $0.options(of: labels) }.map(\.id)
    let row = try await bench.add("Row")
    try await bench.writes.set(.options(options), of: .property(labels), in: [row])
    let groups = try await bench.snapshot { $0.grouping = GroupingRule(.property(labels)) }.groups
    let keys = options.map(RowGroup.Key.option)
    #expect(RowSources.groups(of: [row], takenFrom: keys[2], to: keys[1], in: groups) == [row: keys[2]])
    #expect(RowSources.groups(of: [row], takenFrom: RowGroup.Key.none, to: keys[1], in: groups) == [row: keys[1]])
  }

  @Test("should find a new row that is not where it was asked for")
  func shouldFindHomesForEdits() async throws {
    let (bench, rows, groups) = try await Self.grouped()
    let (low, high) = (RowGroup.Key.option(bench.priorities[0]), RowGroup.Key.option(bench.priorities[1]))
    func home(_ row: PageID, _ group: RowGroup.Key?, folded: Set<RowGroup.Key> = []) -> RowGroup.Key? {
      EditHome.group(for: CellPlace(row: row, field: .title, group: group), in: groups) { folded.contains($0.key) }?.key
    }
    #expect(home(rows[0], low) == nil, "it is on screen")
    #expect(home(rows[0], nil) == low && home(rows[0], high) == low, "its template gave it another value")
    #expect(home(rows[1], high, folded: [high]) == high, "the group has to open")
    #expect(home(.new(), low) == nil)
  }
}
