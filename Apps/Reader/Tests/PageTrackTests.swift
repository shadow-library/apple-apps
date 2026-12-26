import Foundation
import SwiftUI
import Testing

@testable import Reader

@Suite("PageTrack", TestTimeLimit.quick)
struct PageTrackTests {
  private static func placed(_ slot: Int, isReversed: Bool = false) -> PageTrack {
    var track = PageTrack(count: 6, width: 300, isReversed: isReversed, slot: slot)
    _ = track.saw(offset: track.x(of: slot), isIdle: false)
    return track
  }

  @Test("should ask for the page again while the strip shows another, and never report that as a turn")
  func shouldPlaceAgain() {
    var track = PageTrack(count: 6, width: 300, isReversed: false, slot: 1)

    #expect(track.saw(offset: 0, isIdle: false) == .place(300))
    #expect(track.phase == .placing)
    #expect(track.saw(offset: 300, isIdle: false) == .none)
    #expect(track.phase == .resting)
  }

  @Test("should put a resting page back when the strip moves by itself")
  func shouldStayWhenLaidOutAgain() {
    var track = Self.placed(3)

    #expect(track.saw(offset: 0, isIdle: false) == .place(900))
    #expect(track.slot == 3)
  }

  @Test("should report a page once the reader has swiped to it")
  func shouldArriveAfterASwipe() {
    var track = Self.placed(2)

    track.scrolled(.interacting)
    #expect(track.saw(offset: 700, isIdle: false) == .none)
    track.scrolled(.decelerating)
    #expect(track.saw(offset: 900, isIdle: false) == .arrived(3))
    track.scrolled(.idle)
    #expect(track.saw(offset: 900, isIdle: true) == .none)
    #expect(track.phase == .resting)
  }

  @Test("should report nothing when a swipe returns to the page it left")
  func shouldIgnoreAReturn() {
    var track = Self.placed(2)

    track.scrolled(.interacting)
    #expect(track.saw(offset: 640, isIdle: false) == .none)
    #expect(track.saw(offset: 600, isIdle: true) == .none)
    #expect(track.slot == 2)
  }

  @Test("should not report a turn it was asked to make, and let a touch take it over")
  func shouldTurn() {
    var track = Self.placed(2)

    track.turn(to: 3)
    track.scrolled(.animating)
    #expect(track.saw(offset: 750, isIdle: false) == .none)
    #expect(track.phase == .turning)
    track.scrolled(.interacting)
    #expect(track.saw(offset: 600, isIdle: true) == .arrived(2))
  }

  @Test("should lay a right-to-left book out from the right")
  func shouldReverse() {
    var track = Self.placed(1, isReversed: true)

    #expect(track.x(of: 0) == 1_500)
    track.scrolled(.interacting)
    #expect(track.saw(offset: 900, isIdle: true) == .arrived(2))
  }

  @Test("should build only the pages near the one on screen")
  func shouldBuildNearPages() {
    #expect(Self.placed(0).built == 0..<3)
    #expect(Self.placed(3).built == 1..<6)
  }
}
