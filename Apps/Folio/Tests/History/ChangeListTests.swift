import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Change list", TestTimeLimit.quick)
struct ChangeListTests {
  private func snapshot(_ page: PageRecord, _ blocks: [BlockBranch]) -> PageSnapshot { PageSnapshot(PageContent(page, blocks: BlockTree(page.id, blocks))) }

  @Test func shouldFoldAwayWhatNothingHappenedTo() throws {
    let page = PageRecord(id: .new(), createdAt: 0, title: "Plan", place: PagePlace(.workspace, rank: .first))
    let blocks = (0..<20).map { Block(.paragraph, RichText("Line \($0)")) }
    var changed = blocks
    changed[0].text = "Line zero"
    changed.append(Block(.todo, "New"))
    let diff = SnapshotDiff(from: snapshot(page, blocks.map { BlockBranch($0) }), to: snapshot(page, changed.map { BlockBranch($0) }))
    let list = ChangeList(diff, values: [])
    #expect(list.added == 1 && list.removed == 0 && list.changed == 1 && !list.isEmpty && list.page.isEmpty)
    let folded = list.sections.compactMap { section -> Int? in
      guard case .folded(_, _, let blocks) = section else { return nil }
      return blocks
    }
    #expect(folded.count == 1 && folded.allSatisfy { $0 > 10 })
    #expect(Set(list.sections.map(\.id)).count == list.sections.count)
  }

  @Test func shouldBeEmptyWhenNothingChanged() {
    let page = PageRecord(id: .new(), createdAt: 0, title: "Plan", place: PagePlace(.workspace, rank: .first))
    let same = snapshot(page, [BlockBranch(Block(.paragraph, "One"))])
    #expect(ChangeList(SnapshotDiff(from: same, to: same), values: []).isEmpty)
  }

  @Test func shouldShowATableRowInTheOrderOfItsColumns() throws {
    var table = BlockAttributes()
    table.tableColumns = [TableColumn(id: "b"), TableColumn(id: "a")]
    var row = BlockAttributes()
    row.cells = ["a": "one", "b": "two"]
    let (head, body) = (Block(.table, attributes: table), Block(.tableRow, attributes: row))
    let page = PageRecord(id: .new(), createdAt: 0, title: "Plan", place: PagePlace(.workspace, rank: .first))
    let list = ChangeList(SnapshotDiff(from: snapshot(page, []), to: snapshot(page, [BlockBranch(head, [BlockBranch(body)])])), values: [])
    let lines = list.sections.flatMap { section -> [ChangeLine] in
      switch section {
      case .lines(_, let lines), .folded(_, let lines, _): lines
      }
    }
    #expect(lines.last?.pieces.map(\.text.plain).joined() == "two  |  one")
  }

  @Test func shouldTellTheChangesOfALineInWords() {
    let diff = TextDiff(from: "Call the bank", to: "Call the plumber")
    #expect(DiffText.side(diff, .removed).map(\.text.plain).joined() == "Call the bank")
    #expect(DiffText.side(diff, .added).map(\.text.plain).joined() == "Call the plumber")
    #expect(String(DiffText.attributed(diff.pieces).characters) == diff.pieces.map(\.text.plain).joined())
    #expect(DiffText.spokenSide(DiffText.side(diff, .removed)).hasPrefix("Call the bank."))
    #expect(DiffText.spokenSide([DiffPiece(change: .same, text: "Call")]) == "Call")
  }

  @Test func shouldKeepHistoryIdsUnderTheirArea() {
    let fixed = HistoryAccessibilityID.fixed
    #expect(fixed.allSatisfy { $0.hasPrefix("folio.history.") && $0.split(separator: ".").count >= 4 })
    #expect(Set(fixed).count == fixed.count)
  }
}
