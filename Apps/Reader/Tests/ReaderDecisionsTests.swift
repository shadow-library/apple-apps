import CoreGraphics
import Foundation
import ReaderCore
import SwiftUI
import Testing

@testable import Reader

#if canImport(AppKit)
  import AppKit
#endif

@Suite("Reader decisions", TestTimeLimit.quick)
struct ReaderDecisionsTests {
  private static func chapters(_ count: Int) throws -> [ChapterID] {
    try (1...count).map { try #require(ChapterID("c\($0)")) }
  }

  private static func tap(_ x: CGFloat, _ y: CGFloat = 50, layout: TapZoneLayout = .standard, rtl: Bool = false, vertical: Bool = false) -> TapAction {
    TapZones.action(at: CGPoint(x: x, y: y), in: CGSize(width: 100, height: 100), layout: layout, isRightToLeft: rtl, isVertical: vertical)
  }

  @Test("should turn forward on the right, back on the left and show the controls in the middle")
  func shouldMapTapZones() {
    #expect(Self.tap(90) == .forward)
    #expect(Self.tap(10) == .back)
    #expect(Self.tap(50) == .toggleChrome)
  }

  @Test("should mirror the sides for a right-to-left book and for the swapped layout, and cancel each other out")
  func shouldMirrorTapZones() {
    #expect(Self.tap(10, rtl: true) == .forward)
    #expect(Self.tap(10, layout: .swapped) == .forward)
    #expect(Self.tap(10, layout: .swapped, rtl: true) == .back)
  }

  @Test("should move forward from the bottom and back from the top while scrolling, whatever the book's direction")
  func shouldMapVerticalTapZones() {
    #expect(Self.tap(50, 90, vertical: true) == .forward)
    #expect(Self.tap(50, 10, rtl: true, vertical: true) == .back)
    #expect(Self.tap(10, 50, vertical: true) == .toggleChrome)
    #expect(Self.tap(50, 90, layout: .swapped, vertical: true) == .back)
  }

  @Test("should only toggle the controls when tap zones are off or the page has no size")
  func shouldToggleWhenOff() {
    #expect(Self.tap(90, layout: .off) == .toggleChrome)
    #expect(TapZones.action(at: CGPoint(x: 90, y: 50), in: .zero, layout: .standard, isRightToLeft: false, isVertical: false) == .toggleChrome)
  }

  @Test("should hide the controls on the first tap and turn the page only once they are hidden")
  func shouldHideControlsBeforeTurning() {
    var chrome = ReaderChrome()

    #expect(chrome.handle(.toggleChrome) == nil)
    #expect(chrome.showsControls)
    #expect(chrome.handle(.forward) == nil)
    #expect(!chrome.showsControls)
    #expect(chrome.handle(.forward) == .forward)
  }

  @Test("should keep the controls up while pinned or while a sheet is open")
  func shouldKeepPinnedControls() {
    var chrome = ReaderChrome()
    chrome.isPinned = true

    chrome.didScroll()
    #expect(chrome.showsControls)
    #expect(chrome.handle(.forward) == .forward)

    chrome.isPinned = false
    chrome.present(.contents)
    chrome.hide()
    #expect(chrome.showsControls)
    chrome.dismissSheet()
    chrome.hide()
    #expect(!chrome.showsControls)
  }

  @Test("should slide the continuous window rather than grow it past its capacity")
  func shouldSlideWindow() throws {
    let order = try Self.chapters(5)
    var window = ContinuousWindow(order: order, around: order[1])

    let moves = [window.extendForward(), window.extendForward()]
    #expect(moves == [true, true])
    #expect(window.chapters == Array(order[1...3]))
    let slid = window.extendForward()
    #expect(slid)
    #expect(window.chapters == Array(order[2...4]))
    let pastEnd = window.extendForward()
    #expect(!pastEnd)
    let back = window.extendBackward()
    #expect(back)
    #expect(window.chapters == Array(order[1...3]))
  }

  @Test("should start the window at the first chapter when the asked one is unknown")
  func shouldFallBackToFirstChapter() throws {
    let order = try Self.chapters(3)

    #expect(ContinuousWindow(order: order, around: ChapterID("missing")).chapters == [order[0]])
    #expect(ContinuousWindow(order: [], around: nil).chapters.isEmpty)
  }

  @Test("should not ask about another device when asking is off, nothing conflicts or the reader has no place")
  func shouldNotAskWithoutConflict() throws {
    let order = try Self.chapters(3)
    let numbers = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0 + 1) })
    let here = ReadingAnchor(chapter: order[0], fraction: .start, paragraphIndex: 0, paragraphHash: nil)

    #expect(ConflictDecision.prompt(for: nil, at: here, chapterNumbers: numbers, order: order, asks: true, quietThroughMillis: nil, answered: [:]) == nil)
    #expect(ConflictDecision.prompt(for: nil, at: nil, chapterNumbers: numbers, order: order, asks: false, quietThroughMillis: nil, answered: [:]) == nil)
  }

  @Test("should offer to mark a completed novel finished at its end, once it is not already finished")
  func shouldOfferFinish() throws {
    let order = try Self.chapters(2)
    let end = ReadingAnchor(chapter: order[1], fraction: .end, paragraphIndex: 0, paragraphHash: nil)
    let middle = ReadingAnchor(chapter: order[0], fraction: .end, paragraphIndex: 0, paragraphHash: nil)

    #expect(FinishDecision.prompt(at: end, order: order, publication: .completed, status: .reading, followed: false, hasSource: true) == .finished)
    #expect(FinishDecision.prompt(at: end, order: order, publication: .completed, status: .finished, followed: false, hasSource: true) == nil)
    #expect(FinishDecision.prompt(at: middle, order: order, publication: .completed, status: .reading, followed: false, hasSource: true) == nil)
  }

  @Test("should say an ongoing novel is caught up and offer to follow it only when it has a source and is not followed")
  func shouldOfferCaughtUp() throws {
    let order = try Self.chapters(2)
    let end = ReadingAnchor(chapter: order[1], fraction: .end, paragraphIndex: 0, paragraphHash: nil)

    #expect(FinishDecision.prompt(at: end, order: order, publication: .ongoing, status: .reading, followed: false, hasSource: true) == .caughtUp(canFollow: true))
    #expect(FinishDecision.prompt(at: end, order: order, publication: .ongoing, status: .reading, followed: true, hasSource: true) == .caughtUp(canFollow: false))
    #expect(FinishDecision.prompt(at: end, order: order, publication: nil, status: nil, followed: false, hasSource: false) == .caughtUp(canFollow: false))
  }
}

@Suite("ScrubberScale", TestTimeLimit.quick)
struct ScrubberScaleTests {
  @Test("should give each chapter room by its length")
  func shouldWeightByWords() {
    let scale = ScrubberScale(weights: [100, 300])

    #expect(scale.value(chapter: 0, fraction: 1) == 0.25)
    #expect(scale.value(chapter: 1, fraction: 0.5) == 0.625)
    #expect(scale.place(at: 0.125) == (0, 0.5))
    #expect(scale.place(at: 0.625).chapter == 1)
    #expect(scale.place(at: 1) == (1, 1))
    #expect(scale.ticks == [0.25])
  }

  @Test("should share the room equally when no chapter has a word count and skip chapters with none")
  func shouldHandleMissingCounts() {
    let even = ScrubberScale(weights: [0, 0])
    let gap = ScrubberScale(weights: [10, 0, 10])

    #expect(even.place(at: 0.75) == (1, 0.5))
    #expect(gap.place(at: 0.5).chapter == 2)
    #expect(ScrubberScale(weights: []).place(at: 0.5) == (0, 0))
  }

  @Test("should leave out tick marks when there are too many chapters to tell apart")
  func shouldLimitTicks() {
    #expect(ScrubberScale(weights: Array(repeating: 1, count: ScrubberScale.tickLimit + 1)).ticks.isEmpty)
    #expect(ScrubberScale(weights: [1]).ticks.isEmpty)
  }
}

@MainActor
@Suite("ReaderKeyPresses", TestTimeLimit.quick)
struct ReaderKeyPressesTests {
  @Test("should turn with arrows, page keys, J, K and Space, and Shift-Space backwards")
  func shouldMapKeys() {
    #expect(ReaderKeyPresses.command(key: .rightArrow, modifiers: []) == .right)
    #expect(ReaderKeyPresses.command(key: .leftArrow, modifiers: []) == .left)
    #expect(ReaderKeyPresses.command(key: .pageDown, modifiers: []) == .forward)
    #expect(ReaderKeyPresses.command(key: .pageUp, modifiers: []) == .back)
    #expect(ReaderKeyPresses.command(key: KeyEquivalent("j"), modifiers: []) == .forward)
    #expect(ReaderKeyPresses.command(key: KeyEquivalent("k"), modifiers: []) == .back)
    #expect(ReaderKeyPresses.command(key: .space, modifiers: []) == .forward)
    #expect(ReaderKeyPresses.command(key: .space, modifiers: .shift) == .back)
  }

  @Test("should leave modified arrows to text selection and the system")
  func shouldIgnoreModifiedKeys() {
    #expect(ReaderKeyPresses.command(key: .rightArrow, modifiers: .shift) == nil)
    #expect(ReaderKeyPresses.command(key: .leftArrow, modifiers: .option) == nil)
    #expect(ReaderKeyPresses.command(key: .rightArrow, modifiers: .command) == nil)
    #expect(ReaderKeyPresses.command(key: .space, modifiers: .command) == nil)
  }

  @Test("should turn the way an arrow points, so the left arrow goes forward in a right-to-left book")
  func shouldFollowVisualDirection() {
    #expect(ReaderKeyCommand.right.step(isRightToLeft: false) == 1)
    #expect(ReaderKeyCommand.left.step(isRightToLeft: false) == -1)
    #expect(ReaderKeyCommand.left.step(isRightToLeft: true) == 1)
    #expect(ReaderKeyCommand.right.step(isRightToLeft: true) == -1)
    #expect(ReaderKeyCommand.forward.step(isRightToLeft: true) == 1)
    #expect(ReaderKeyCommand.back.step(isRightToLeft: true) == -1)
  }
}

#if os(macOS)
  @MainActor
  @Suite("ReaderKeys", TestTimeLimit.quick)
  struct ReaderKeysTests {
    private static func key(_ characters: String, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
      try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
    }

    private static func special(_ key: NSEvent.SpecialKey, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
      try Self.key(String(Character(key.unicodeScalar)), modifiers)
    }

    @Test("should turn with unmodified arrows, page keys, J, K and Space, and Shift-Space backwards")
    func shouldMapKeys() throws {
      #expect(ReaderKeys.command(for: try Self.special(.rightArrow)) == .right)
      #expect(ReaderKeys.command(for: try Self.special(.leftArrow)) == .left)
      #expect(ReaderKeys.command(for: try Self.special(.pageDown)) == .forward)
      #expect(ReaderKeys.command(for: try Self.special(.pageUp)) == .back)
      #expect(ReaderKeys.command(for: try Self.key("j")) == .forward)
      #expect(ReaderKeys.command(for: try Self.key("k")) == .back)
      #expect(ReaderKeys.command(for: try Self.key(" ")) == .forward)
      #expect(ReaderKeys.command(for: try Self.key(" ", .shift)) == .back)
    }

    @Test("should leave modified arrows and other keys to the text view")
    func shouldIgnoreOtherKeys() throws {
      #expect(ReaderKeys.command(for: try Self.special(.rightArrow, .shift)) == nil)
      #expect(ReaderKeys.command(for: try Self.special(.leftArrow, .option)) == nil)
      #expect(ReaderKeys.command(for: try Self.special(.rightArrow, .command)) == nil)
      #expect(ReaderKeys.command(for: try Self.special(.upArrow)) == nil)
      #expect(ReaderKeys.command(for: try Self.key("j", .command)) == nil)
      #expect(ReaderKeys.command(for: try Self.key("x")) == nil)
    }

    @Test("should count the keys the text view scrolls with as the reader moving")
    func shouldSpotScrollingKeys() throws {
      #expect(ReaderKeys.scrolls(try Self.special(.upArrow)))
      #expect(ReaderKeys.scrolls(try Self.special(.downArrow)))
      #expect(ReaderKeys.scrolls(try Self.special(.end)))
      #expect(!ReaderKeys.scrolls(try Self.key("x")))
    }
  }
#endif

@MainActor
@Suite("ReaderRequest", TestTimeLimit.quick)
struct ReaderRequestTests {
  @Test("should keep its novel, place and search words through scene restoration")
  func shouldRoundTrip() throws {
    let anchor = ReadingAnchor(chapter: try #require(ChapterID("c2")), fraction: ReadingFraction(clamping: 0.25), paragraphIndex: 3, paragraphHash: nil)
    let request = ReaderRequest(novel: try LibraryHarness.novel("glass-stair"), anchor: anchor, highlight: "  glass  ")

    let decoded = try JSONDecoder().decode(ReaderRequest.self, from: try JSONEncoder().encode(request))

    #expect(decoded == request)
    #expect(decoded.highlight == "glass")
  }

  @Test("should reopen a window restored in a later launch at the latest place, and keep the place of one opened in this launch")
  func shouldDropPlaceOnRestore() throws {
    let anchor = ReadingAnchor(chapter: try #require(ChapterID("c2")), fraction: ReadingFraction(clamping: 0.25), paragraphIndex: 3, paragraphHash: nil)
    let request = ReaderRequest(novel: try LibraryHarness.novel("glass-stair"), anchor: anchor, highlight: "glass")
    let value = ReaderOpening.window(for: request)

    let saved = try JSONDecoder().decode(ReaderWindowValue.self, from: try JSONEncoder().encode(value))
    let restored = ReaderOpening.request(in: saved, launch: UUID())

    #expect(ReaderOpening.request(in: saved) == request)
    #expect(restored.novel == request.novel)
    #expect(restored.id == request.id)
    #expect(restored.anchor == nil)
    #expect(restored.highlight == nil)
  }

  @Test("should drop blank search words")
  func shouldDropBlankHighlight() throws {
    #expect(ReaderRequest(novel: try LibraryHarness.novel("glass-stair"), highlight: " \n").highlight == nil)
  }
}
