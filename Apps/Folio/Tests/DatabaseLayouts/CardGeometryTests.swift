import CoreGraphics
import FolioCore
import Testing

@testable import Folio

@Suite("Cards on a board and in a gallery", TestTimeLimit.quick)
struct CardGeometryTests {
  private static let rows = (0..<6).map { _ in PageID.new() }

  private static func places(_ range: Range<Int>) -> [RowPlace] { range.map { RowPlace(row: rows[$0], group: nil) } }

  @Test("should walk along a list and across to the next one that has cards")
  func shouldWalkCards() {
    let lists = [Self.places(0..<3), [], Self.places(3..<5)]
    let map = CardMap(lists)
    #expect(map.along(lists[0][0], by: 1) == lists[0][1] && map.along(lists[0][2], by: 1) == nil && map.along(lists[0][0], by: -1) == nil)
    #expect(map.across(lists[0][2], by: 1) == lists[2][1] && map.across(lists[2][0], by: -1) == lists[0][0] && map.across(lists[2][0], by: 1) == nil)
    #expect(map.along(RowPlace(row: .new(), group: nil), by: 1) == map.first)
  }

  @Test("should go on in the next line where cards follow each other")
  func shouldWrapLines() {
    let places = Self.places(0..<5)
    let map = CardMap(lines: [places], perLine: 2)
    #expect(map.lists.map(\.count) == [2, 2, 1])
    #expect(map.along(places[1], by: 1) == places[2] && map.along(places[2], by: -1) == places[1] && map.across(places[3], by: 1) == places[4])
    #expect(CardMap(lines: [places], perLine: 0).lists.count == 5)
  }

  @Test("should fold empty columns only where the board does not fit")
  func shouldFitColumns() async throws {
    let bench = try await LayoutBench(.board)
    _ = try await bench.add("One", option: 0)
    let snapshot = try await bench.snapshot { $0.grouping = GroupingRule(.property(bench.priority)) }
    let empty = Set(snapshot.groups.filter(\.rows.isEmpty).map(\.key))
    #expect(!empty.isEmpty)
    #expect(BoardFit(snapshot.groups, size: .medium, viewport: 5000, isNarrow: false).collapsed.isEmpty)
    let narrow = BoardFit(snapshot.groups, size: .medium, viewport: 400, isNarrow: false)
    #expect(narrow.collapsed == empty)
    #expect(empty.allSatisfy { narrow.width(of: $0) == BoardFit.strip })
    #expect(BoardFit(snapshot.groups, size: .medium, viewport: 400, isNarrow: false, opened: empty).collapsed.isEmpty)
    #expect(BoardFit(snapshot.groups, size: .medium, viewport: 390, isNarrow: true).width == 334)
    #expect(BoardFit(snapshot.groups.filter(\.rows.isEmpty), size: .medium, viewport: 100, isNarrow: false).collapsed.isEmpty)
  }

  @Test("should drop a card before or after the one it is over")
  func shouldInsertCards() {
    let frames = [(id: Self.rows[0], frame: CGRect(x: 0, y: 0, width: 200, height: 80)), (id: Self.rows[1], frame: CGRect(x: 0, y: 90, width: 200, height: 80))]
    let upper = BoardInsertion(.none, at: 100, in: frames, arranges: true, spacing: 10)
    #expect(upper.spot == .before(Self.rows[1]) && upper.line == 85)
    let lower = BoardInsertion(.none, at: 160, in: frames, arranges: true, spacing: 10)
    #expect(lower.spot == .after(Self.rows[1]) && lower.line == 175)
    #expect(BoardInsertion(.none, at: 20, in: [], arranges: true, spacing: 10).spot == .last)
    let sorted = BoardInsertion(.none, at: 160, in: frames, arranges: false, spacing: 10)
    #expect(sorted.spot == nil && sorted.line == nil)
  }

  @Test("should order columns by where they are dropped, whichever way the owner reads")
  func shouldOrderColumns() {
    let options = (0..<3).map { _ in OptionID.new() }
    let frames = Dictionary(uniqueKeysWithValues: options.enumerated().map { (RowGroup.Key.option($1), CGRect(x: CGFloat($0) * 100, y: 0, width: 90, height: 500)) })
      .merging([.none: CGRect(x: 300, y: 0, width: 90, height: 500)]) { first, _ in first }
    #expect(BoardOrder.spot(for: options[0], at: 270, in: frames)?.spot == .after(options[2]))
    #expect(BoardOrder.spot(for: options[2], at: 10, in: frames)?.spot == .before(options[0]) && BoardOrder.spot(for: options[2], at: 10, in: frames)?.line == 0)
    #expect(BoardOrder.spot(for: options[0], at: 20, in: frames) == nil && BoardOrder.spot(for: options[0], at: 110, in: frames) == nil)
    #expect(BoardOrder.spot(for: options[0], at: 180, in: frames)?.spot == .after(options[1]))
    #expect(BoardOrder.spot(for: options[0], at: 270, in: frames, isReversed: true)?.spot == .before(options[2]))
    #expect(BoardOrder.spot(for: options[0], at: 900, in: frames)?.spot == .after(options[2]))
  }

  @Test("should mark the gap beside the nearest card of the line under the pointer")
  func shouldInsertInAGallery() throws {
    let places = Self.places(0..<3)
    let frames = [
      places[0]: CGRect(x: 0, y: 0, width: 100, height: 100), places[1]: CGRect(x: 110, y: 0, width: 100, height: 100), places[2]: CGRect(x: 0, y: 110, width: 100, height: 100),
    ]
    func insertion(_ x: CGFloat, _ y: CGFloat, isReversed: Bool = false) -> GalleryInsertion? {
      GalleryInsertion(at: CGPoint(x: x, y: y), in: frames, arranges: true, isReversed: isReversed, spacing: 10)
    }
    #expect(insertion(20, 50)?.spot == .before(places[0].row) && insertion(80, 50)?.spot == .after(places[0].row))
    #expect(insertion(300, 50)?.spot == .after(places[1].row) && insertion(300, 150)?.spot == .after(places[2].row))
    #expect(insertion(20, 50, isReversed: true)?.spot == .after(places[0].row))
    #expect(insertion(80, 50)?.line == CGRect(x: 104, y: 0, width: 2, height: 100))
    #expect(GalleryInsertion(at: .zero, in: [:], arranges: true, isReversed: false, spacing: 10) == nil)
    #expect(try #require(GalleryInsertion(at: .zero, in: frames, arranges: false, isReversed: false, spacing: 10)).spot == nil)
    #expect(GalleryLines.count(width: 1000, least: 240, spacing: 12) == 4 && GalleryLines.count(width: 100, least: 240, spacing: 12) == 1)
  }

  @Test("should move rows by one place among those they stand with")
  func shouldFindSiblings() {
    let siblings = RowSiblings(rows: Array(Self.rows.prefix(4)))
    #expect(siblings.up([Self.rows[2]]) == .before(Self.rows[1]) && siblings.down([Self.rows[2]]) == .after(Self.rows[3]))
    #expect(siblings.up([Self.rows[0]]) == nil && siblings.down([Self.rows[3]]) == nil && siblings.up([Self.rows[5]]) == nil)
    #expect(siblings.up([Self.rows[1], Self.rows[3]]) == .before(Self.rows[0]) && siblings.down([Self.rows[1], Self.rows[3]]) == nil)
  }
}
