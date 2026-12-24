import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Folder order", TestTimeLimit.quick)
nonisolated struct FolderOrderTests {
  private let pages = (0..<4).map { _ in PageID.new() }

  @Test func shouldMoveAPageDownBeforeTheOneItLandsOn() {
    var order = FolderOrder(pages)
    #expect(order.move([0], to: 3) == FolderOrder.Move(pages: [pages[0]], position: .before(pages[3])))
    #expect(order.pages == [pages[1], pages[2], pages[0], pages[3]])
  }

  @Test func shouldMoveToTheEndAndTheStart() {
    var order = FolderOrder(pages)
    #expect(order.move([1], to: 4) == FolderOrder.Move(pages: [pages[1]], position: .last))
    #expect(order.move([3], to: 0) == FolderOrder.Move(pages: [pages[1]], position: .before(pages[0])))
    #expect(order.pages == [pages[1], pages[0], pages[2], pages[3]])
  }

  @Test func shouldKeepSeveralInTheirOrder() {
    var order = FolderOrder(pages)
    #expect(order.move([0, 2], to: 1) == FolderOrder.Move(pages: [pages[0], pages[2]], position: .before(pages[1])))
    #expect(order.pages == [pages[0], pages[2], pages[1], pages[3]])
  }

  @Test func shouldAskForNothingWhenNothingMoves() {
    var order = FolderOrder(pages)
    #expect(order.move([1], to: 1) == nil && order.move([1], to: 2) == nil && order.move([], to: 0) == nil && order.move([9], to: 0) == nil)
    #expect(order.pages == pages)
  }

  @Test func shouldStepOnePlace() {
    var order = FolderOrder(pages)
    #expect(!order.canStep(pages[0], by: -1) && order.canStep(pages[0], by: 1) && !order.canStep(pages[3], by: 1) && !order.canStep(PageID.new(), by: 1))
    #expect(order.step(pages[1], by: 1) == FolderOrder.Move(pages: [pages[1]], position: .before(pages[3])))
    #expect(order.step(pages[1], by: 1) == FolderOrder.Move(pages: [pages[1]], position: .last))
    #expect(order.step(pages[0], by: -1) == nil)
    #expect(order.step(pages[2], by: -1) == FolderOrder.Move(pages: [pages[2]], position: .before(pages[0])))
    #expect(order.pages == [pages[2], pages[0], pages[3], pages[1]])
  }
}
