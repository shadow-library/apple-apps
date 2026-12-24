import CoreGraphics
import Testing

@testable import Folio

@Suite("Scrolling and hit testing in the layouts", TestTimeLimit.quick)
struct ScrollGeometryTests {
  @Test("should scroll faster the nearer a drag is to an edge, and not at all in the middle")
  func shouldScrollNearEdges() {
    let edge = EdgeScroll(zone: 50, speed: 1000)
    #expect(edge.velocity(at: 0, in: 400) == -1000 && edge.velocity(at: -80, in: 400) == -1000)
    #expect(edge.velocity(at: 25, in: 400) == -500 && edge.velocity(at: 375, in: 400) == 500)
    #expect(edge.velocity(at: 50, in: 400) == 0 && edge.velocity(at: 200, in: 400) == 0 && edge.velocity(at: 350, in: 400) == 0)
    #expect(edge.velocity(at: 60, in: 80) == 0 && edge.velocity(at: 80, in: 80) == 1000 && edge.velocity(at: 0, in: 0) == 0)
  }

  @Test("should go on from where a drag is, not from where it came near the edge")
  func shouldFollowTheLatestPoint() async throws {
    let scroller = EdgeScroller()
    var steps = [String]()
    for name in ["earlier", "latest"] {
      scroller.run(CGVector(dx: 0, dy: 100)) { distance in
        steps.append(name)
        return distance.height <= 0
      }
    }
    while steps.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    scroller.stop()
    #expect(steps == ["latest"])
  }

  @Test("should stop scrolling at the ends of the content")
  func shouldStayWithinTheContent() {
    let place = ScrollPlace(offset: CGPoint(x: 0, y: 90), viewport: CGSize(width: 100, height: 100), content: CGSize(width: 80, height: 200))
    #expect(place.moved(by: CGSize(width: 40, height: 40)) == CGPoint(x: 0, y: 100))
    #expect(place.moved(by: CGSize(width: -10, height: -200)) == CGPoint(x: 0, y: 0))
    #expect(place.moved(by: CGSize(width: 10, height: 0)) == nil)
    #expect(place.content(at: CGPoint(x: 5, y: 10)) == CGPoint(x: 5, y: 100))
  }

  @Test("should scroll no further than it takes to show something")
  func shouldRevealWithTheLeastScrolling() {
    #expect(ScrollPlace.reveal(120...160, offset: 100, viewport: 200) == nil)
    #expect(ScrollPlace.reveal(80...120, offset: 100, viewport: 200) == 80)
    #expect(ScrollPlace.reveal(280...340, offset: 100, viewport: 200) == 140)
    #expect(ScrollPlace.reveal(110...150, offset: 100, viewport: 200, start: 40) == 70)
    #expect(ScrollPlace.reveal(260...290, offset: 100, viewport: 200, end: 30) == 120)
    #expect(ScrollPlace.reveal(100...900, offset: 300, viewport: 200, start: 20) == 80)
    #expect(ScrollPlace.reveal(0...20, offset: 10, viewport: 200, start: 40) == 0)
  }

  @Test("should count from the edge where reading starts")
  func shouldTurnPositionsAround() {
    let (left, right) = (ReadingAxis(isReversed: false), ReadingAxis(isReversed: true))
    #expect(left.leading(30, in: 100) == 30 && right.leading(30, in: 100) == 70)
    #expect(left.distance(12) == 12 && right.distance(12) == -12)
    #expect(right.offset(0, content: 500, viewport: 100) == 400 && right.offset(400, content: 500, viewport: 100) == 0)
    #expect(right.offset(0, content: 50, viewport: 100) == 0 && left.offset(40, content: 500, viewport: 100) == 40)
  }

  @Test("should find the item at a height, and the nearest one beyond both ends")
  func shouldFindItems() throws {
    let frames = [("a", CGRect(x: 0, y: 0, width: 10, height: 20)), ("b", CGRect(x: 0, y: 30, width: 10, height: 40)), ("c", CGRect(x: 0, y: 70, width: 10, height: 20))].map {
      (id: $0.0, frame: $0.1)
    }
    func item(at y: CGFloat) -> [Int]? { FrameSearch.item(at: y, in: frames).map { [$0.index, $0.isLowerHalf ? 1 : 0] } }
    #expect(item(at: -50) == [0, 0] && item(at: 5) == [0, 0] && item(at: 15) == [0, 1])
    #expect(item(at: 25) == [1, 0] && item(at: 60) == [1, 1] && item(at: 71) == [2, 0] && item(at: 500) == [2, 1])
    #expect(FrameSearch.item(at: 5, in: [(id: String, frame: CGRect)]()) == nil)
  }
}
