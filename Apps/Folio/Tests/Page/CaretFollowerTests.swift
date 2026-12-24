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
