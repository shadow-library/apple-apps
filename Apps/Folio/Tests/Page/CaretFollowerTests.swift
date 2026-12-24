import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Caret follower", TestTimeLimit.quick)
nonisolated struct CaretFollowerTests {
  private let blocks = (0..<4).map { _ in BlockID.new() }

  @Test func shouldShowTheBlockTheCaretWentTo() {
    #expect(CaretFollower.block(from: .none, to: .caret(blocks[1], 0)) == blocks[1])
    #expect(CaretFollower.block(from: .caret(blocks[0], 3), to: .caret(blocks[1], 0)) == blocks[1])
  }

  @Test func shouldStayWhileTheCaretMovesInItsBlock() {
    #expect(CaretFollower.block(from: .caret(blocks[0], 0), to: .caret(blocks[0], 5)) == nil)
    #expect(CaretFollower.block(from: .caret(blocks[0], 0), to: .none) == nil)
  }

  @Test func shouldFollowTheEndThatMoved() {
    #expect(CaretFollower.block(from: .blocks([blocks[0]]), to: .blocks([blocks[0], blocks[1]])) == blocks[1])
    #expect(CaretFollower.block(from: .blocks([blocks[1], blocks[2]]), to: .blocks([blocks[0], blocks[1], blocks[2]])) == blocks[0])
    #expect(CaretFollower.block(from: .blocks([blocks[0], blocks[1]]), to: .blocks([blocks[0], blocks[1]])) == nil)
  }

  @Test func shouldNotJumpWhenAllIsSelected() {
    #expect(CaretFollower.block(from: .caret(blocks[1], 0), to: .blocks(blocks)) == nil)
  }
}

@Suite("Depth of a place on its line", TestTimeLimit.quick)
nonisolated struct CaretDepthTests {
  @Test func shouldShowAShortTextWhole() {
    let block = Block(.paragraph, "Short")
    let tree = BlockTree(.new(), [BlockBranch(block)])
    #expect(CaretFollower.depth(of: .text(block.id), at: 3, on: block.id, in: tree) == nil)
  }

  @Test func shouldKnowHowFarDownALongTextIs() {
    let block = Block(.paragraph, RichText(String(repeating: "word ", count: 200)))
    let tree = BlockTree(.new(), [BlockBranch(block)])
    let depths = [0, 250, 1000, 5000].map { CaretFollower.depth(of: .text(block.id), at: $0, on: block.id, in: tree) }
    #expect(depths == [0, 0.25, 1, 1])
  }

  @Test func shouldKnowTheRowOfATable() {
    let rows = (0..<4).map { _ in Block(.tableRow) }
    let table = Block(.table)
    let tree = BlockTree(.new(), [BlockBranch(table, rows.map { BlockBranch($0) })])
    #expect(CaretFollower.depth(of: .cell(rows[1].id, column: "a"), at: 0, on: table.id, in: tree) == 0.375)
    #expect(CaretFollower.depth(of: .cell(rows[1].id, column: "a"), at: 0, on: rows[0].id, in: tree) == nil)
  }
}
