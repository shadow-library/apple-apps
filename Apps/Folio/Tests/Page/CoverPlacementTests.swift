import CoreGraphics
import Testing

@testable import Folio

@Suite("Cover placement", TestTimeLimit.quick)
nonisolated struct CoverPlacementTests {
  private let band = CGSize(width: 400, height: 100)

  @Test func shouldFillTheBandWithTheWholeWidth() {
    let placement = CoverPlacement(width: 800, height: 600, in: band)
    #expect(placement.size == CGSize(width: 400, height: 300) && placement.hidden == 200)
    #expect(placement.top(at: 0) == 0 && placement.top(at: 500) == -100 && placement.top(at: 1000) == -200 && placement.top(at: 4000) == -200)
  }

  @Test func shouldNotMoveAWidePicture() {
    let placement = CoverPlacement(width: 1000, height: 100, in: band)
    #expect(placement.size == CGSize(width: 1000, height: 100) && !placement.canMove && placement.place(500, draggedBy: 40) == 500 && placement.top(at: 700) == 0)
  }

  @Test func shouldFollowTheFinger() {
    let placement = CoverPlacement(width: 400, height: 300, in: band)
    #expect(placement.place(500, draggedBy: 20) == 400, "dragging down shows more of the top")
    #expect(placement.place(500, draggedBy: -400) == 1000 && placement.place(500, draggedBy: 400) == 0)
  }

  @Test(arguments: [(nil, 10), (10, nil), (0, 0)] as [(Int?, Int?)]) func shouldShowAPictureOfUnknownSize(width: Int?, height: Int?) {
    let placement = CoverPlacement(width: width, height: height, in: band)
    #expect(placement.size == band && !placement.canMove)
  }
}
