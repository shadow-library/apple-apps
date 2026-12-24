import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Outline position", TestTimeLimit.quick)
nonisolated struct OutlinePositionTests {
  private let rows = (0..<6).map { _ in BlockID.new() }

  @Test func shouldFollowTheFirstLineOnScreen() {
    let lines: [(heading: BlockID, line: BlockID?)] = [(rows[1], rows[1]), (rows[4], rows[4])]
    let found = rows.map { OutlinePosition.current(lines, in: rows, top: $0) }
    #expect(found == [nil, rows[1], rows[1], rows[1], rows[4], rows[4]])
  }

  @Test func shouldPassOverAHeadingThatShowsOnNoLine() {
    let folded = BlockID.new()
    #expect(OutlinePosition.current([(rows[0], rows[0]), (folded, folded), (folded, nil)], in: rows, top: rows[3]) == rows[0])
  }

  @Test func shouldNameNoneWithoutALineOnScreen() {
    #expect(OutlinePosition.current([(rows[0], rows[0])], in: rows, top: nil) == nil)
    #expect(OutlinePosition.current([(rows[0], rows[0])], in: rows, top: BlockID.new()) == nil)
  }

  @Test func shouldFindAHeadingInsideAColumnByItsLine() {
    let inside = BlockID.new()
    #expect(OutlinePosition.current([(rows[0], rows[0]), (inside, rows[2])], in: rows, top: rows[2]) == inside)
  }
}
