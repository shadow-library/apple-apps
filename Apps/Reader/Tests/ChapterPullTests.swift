import CoreGraphics
import SwiftUI
import Testing

@testable import Reader

@Suite("ChapterPull", TestTimeLimit.quick)
struct ChapterPullTests {
  private static func tracker(above: CGFloat, below: CGFloat, allowed: Set<VerticalEdge> = [.top, .bottom]) -> ChapterPullTracker {
    var tracker = ChapterPullTracker()
    tracker.began(above: above, below: below, height: 800, allowed: allowed)
    return tracker
  }

  @Test("should be ready only once the page is held far past its edge")
  func shouldNeedALongPull() throws {
    let tracker = Self.tracker(above: 900, below: 0)
    let slight = try #require(tracker.pull(above: 940, below: -40))
    #expect(slight.edge == .bottom)
    #expect(!slight.isReady)
    #expect(try #require(tracker.pull(above: 1020, below: -120)).isReady)
  }

  @Test("should need a shorter pull on a low screen, but never a longer one on a tall screen")
  func shouldFollowTheScreensHeight() {
    #expect(ChapterPull.threshold(height: 400) == 60)
    #expect(ChapterPull.threshold(height: 800) == 120)
    #expect(ChapterPull.threshold(height: 1300) == 120)
  }

  @Test("should not pull with a drag that started away from the edge")
  func shouldIgnoreADragFromTheText() {
    let tracker = Self.tracker(above: 400, below: 300)
    #expect(tracker.pull(above: 900, below: -200) == nil)
    #expect(tracker.pull(above: -200, below: 900) == nil)
  }

  @Test("should pull either way in a chapter that fits the screen, but only towards a chapter that exists")
  func shouldFollowTheNeighbours() {
    #expect(Self.tracker(above: 0, below: 0).pull(above: -100, below: 100)?.edge == .top)
    #expect(Self.tracker(above: 0, below: 0).pull(above: 100, below: -100)?.edge == .bottom)
    #expect(Self.tracker(above: 0, below: 0, allowed: [.bottom]).pull(above: -100, below: 100) == nil)
  }

  @Test("should stop pulling once the finger is lifted")
  func shouldEnd() {
    var tracker = Self.tracker(above: 0, below: 0)
    tracker.ended()
    #expect(tracker.pull(above: -100, below: 100) == nil)
  }
}
