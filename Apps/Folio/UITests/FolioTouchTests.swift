#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  /// What nothing but iOS itself can answer, one question to a test. Plain XCTest rather than flows, which run only under `mise run uitest`: CI runs these, on whichever
  /// iPhone or iPad it has.
  nonisolated final class FolioTouchTests: XCTestCase {
    private static let timeout: TimeInterval = 20
    private static let launchTimeout: TimeInterval = 90

    @MainActor
    override func setUp() async throws {
      continueAfterFailure = false
      try UITestEnvironment.current.requireDefaultContentSize()
      // Held upright an iPad lays its sidebar over the page.
      guard UITestDevice.current.kind == .pad else { return }
      addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
      XCUIDevice.shared.orientation = .landscapeLeft
    }

    // A page's title

    @MainActor
    func testShouldLeaveNoLineBreakInTheTitleAfterReturn() throws {
      let app = try leaveTheTitleWithReturn()
      let title = seen({ words(app, PageAccessibilityID.title) }, until: { $0 == "Trip Plan" })
      XCTAssertEqual(title, "Trip Plan", "Return is no part of a title")
    }

    @MainActor
    func testShouldGoOnToTheTextWithReturnInTheTitle() throws {
      let app = try leaveTheTitleWithReturn()
      app.typeText("Packed. ")
      let expected = "Packed. Four days by the lake, by train both ways."
      let text = seen({ words(app, FolioRow.text(Seeded.block("trip-plan", "intro"))) }, until: { $0 == expected })
      XCTAssertEqual(text, expected, "what is typed after Return goes to the first text; the title reads “\(words(app, PageAccessibilityID.title))”")
    }

    @MainActor
    func testShouldAddNoSpaceToATitleTypedAfterReturn() throws {
      let app = try leaveTheTitleWithReturn()
      placeCaret(atEndOf: element(app, PageAccessibilityID.title))
      app.typeText("s")
      let title = seen({ words(app, PageAccessibilityID.title) }, until: { $0 == "Trip Plans" })
      XCTAssertEqual(title, "Trip Plans", "one letter was typed behind the title")
    }

    // Dragging in the workspace's list

    @MainActor
    func testShouldMoveADraggedPageBesideAnother() throws {
      let (trip, shopping) = (FolioRow.outline(Seeded.page("trip-plan")), FolioRow.outline(Seeded.page("shopping-list")))
      let app = try launch(FolioFlows.workspace, showing: shopping)
      drag(shopping, to: .topEdge, of: trip, in: app)
      let (moved, target) = try places(of: shopping, and: trip, in: app) { $0.minY < $1.minY }
      XCTAssertLessThan(moved.minY, target.minY, "Shopping List was let go above Trip Plan; \(state(ofRowMenuIn: app))")
    }

    @MainActor
    func testShouldMoveADraggedPageIntoAnother() throws {
      let (trip, shopping) = (FolioRow.outline(Seeded.page("trip-plan")), FolioRow.outline(Seeded.page("shopping-list")))
      let app = try launch(FolioFlows.workspace, showing: shopping)
      drag(shopping, to: .middle, of: trip, in: app)
      let (moved, target) = try places(of: shopping, and: trip, in: app) { $0.minX > $1.minX }
      XCTAssertGreaterThan(moved.minX, target.minX, "Shopping List was let go on Trip Plan, which shows it set in; \(state(ofRowMenuIn: app))")
    }

    /// Favorites are moved by the list itself. When this passes and the two above do not, the gesture is right and the rows get no drop.
    @MainActor
    func testShouldMoveADraggedFavoriteBesideAnother() throws {
      let (home, garden) = (FolioRow.favorite(Seeded.page("home")), FolioRow.favorite(Seeded.page("garden-redesign")))
      let app = try launch(FolioFlows.workspace, showing: garden)
      drag(garden, to: .topEdge, of: home, in: app)
      let (moved, target) = try places(of: garden, and: home, in: app) { $0.minY < $1.minY }
      XCTAssertLessThan(moved.minY, target.minY, "Garden Redesign was let go above Home; \(state(ofRowMenuIn: app))")
    }

    // A long page

    /// The end of the page would stop a scroll to its last heading, wherever it was meant to go. Below this one there is more than a screen.
    @MainActor
    func testShouldShowAHeadingFarDownAtTheTopWhenItIsChosenInTheOutline() throws {
      let app = try openLongPage()
      let heading = Self.longPageBlock("roof")
      tap(app, PageAccessibilityID.options)
      // A menu higher than the screen scrolls inside itself.
      for _ in 0..<4 where !seen(timeout: 3, { isOnScreen(app, PageAccessibilityID.optionsOutline) }, until: { $0 }) {
        app.collectionViews.allElementsBoundByIndex.last?.swipeUp()
      }
      tap(app, PageAccessibilityID.optionsOutline)
      tap(app, FolioRow.heading(heading))
      let top = app.windows.firstMatch.frame.height / 4
      let isAtTheTop = seen({ isOnScreen(app, FolioRow.text(heading)) && (frame(app, FolioRow.text(heading))?.minY ?? .infinity) < top }, until: { $0 })
      XCTAssertTrue(isAtTheTop, "“Roof” was chosen and belongs above \(Int(top)); on screen are \(textsOnScreen(of: app))")
    }

    @MainActor
    func testShouldKeepWordsWhoseTextScrolledAway() throws {
      let app = try openLongPage()
      let text = FolioRow.text(Self.longPageBlock("intro"))
      placeCaret(atEndOf: element(app, text))
      app.typeText(" twice")
      scrollAwayAndBack(app, from: text)
      let expected = "The north wall was painted twice"
      XCTAssertEqual(seen({ words(app, text) }, until: { $0 == expected }), expected, "typed before the page was scrolled")
    }

    @MainActor
    func testShouldTypeOnAfterATapInATextThatWasScrolledAway() throws {
      let app = try openLongPage()
      let text = FolioRow.text(Self.longPageBlock("intro"))
      placeCaret(atEndOf: element(app, text))
      app.typeText(" twice")
      scrollAwayAndBack(app, from: text)
      placeCaret(atEndOf: element(app, text))
      app.typeText(" today")
      let expected = "The north wall was painted twice today"
      XCTAssertEqual(seen({ words(app, text) }, until: { $0 == expected }), expected, "“today” was typed after scrolling back and a tap")
    }

    // Getting there

    @MainActor
    private func launch(_ launch: UITestLaunch, showing row: String) throws -> XCUIApplication {
      let app = try launch.application(runID: nil)
      app.launch()
      // iOS may bring back the page the test before ended on.
      let (sidebar, back) = (app.buttons["Show Sidebar"].firstMatch, app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch)
      _ = seen(timeout: Self.launchTimeout, { isOnScreen(app, row) || sidebar.exists || back.exists }, until: { $0 })
      if !isOnScreen(app, row), sidebar.exists { sidebar.tap() }
      if !isOnScreen(app, row), UITestDevice.current.kind == .phone, back.exists { back.tap() }
      XCTAssertTrue(seen({ isOnScreen(app, row) }, until: { $0 }), "the workspace does not list “\(row)”: \(app.debugDescription)")
      return app
    }

    @MainActor
    private func openPage(_ page: String, titled title: String, in launch: UITestLaunch) throws -> XCUIApplication {
      let row = FolioRow.outline(page)
      let app = try self.launch(launch, showing: row)
      element(app, row).tap()
      XCTAssertEqual(seen({ words(app, PageAccessibilityID.title) }, until: { $0 == title }), title, "the page opens")
      return app
    }

    @MainActor
    private func openLongPage() throws -> XCUIApplication {
      let app = try openPage(Seeded.id("fo_page", "house-book", in: "uneven"), titled: "House Book", in: FolioFlows.uneven)
      XCTAssertTrue(seen({ isOnScreen(app, FolioRow.text(Self.longPageBlock("intro"))) }, until: { $0 }), "the page shows its first text")
      return app
    }

    @MainActor
    private static func longPageBlock(_ key: String) -> String { Seeded.id("fo_block", "house-book.\(key)", in: "uneven") }

    @MainActor
    private func leaveTheTitleWithReturn() throws -> XCUIApplication {
      let app = try openPage(Seeded.page("trip-plan"), titled: "Trip Plan", in: FolioFlows.workspace)
      placeCaret(atEndOf: element(app, PageAccessibilityID.title))
      try tapReturn(in: app)
      // Until the key has done what it does, the title still reads as it did before.
      pause(1)
      return app
    }

    @MainActor
    private func scrollAwayAndBack(_ app: XCUIApplication, from text: String) {
      for _ in 0..<6 { app.swipeUp() }
      XCTAssertFalse(isOnScreen(app, text), "the text left the screen")
      for _ in 0..<15 where !isOnScreen(app, text) { app.swipeDown() }
      XCTAssertTrue(isOnScreen(app, text), "the text is back; on screen are \(textsOnScreen(of: app))")
    }

    // Touches

    /// The key on the glass, since that of a hardware keyboard, which `typeText` may stand for, can take another way through a field.
    @MainActor
    private func tapReturn(in app: XCUIApplication) throws {
      guard app.keyboards.firstMatch.waitForExistence(timeout: Self.timeout) else {
        throw XCTSkip("No keyboard came up on the screen, as with a hardware keyboard connected to the simulator, so its Return stays unanswered")
      }
      // A title names it Next.
      let name = NSPredicate(format: "label ==[c] 'next' OR label ==[c] 'return' OR identifier BEGINSWITH[c] 'next' OR identifier ==[c] 'return'")
      let key = app.keyboards.buttons.matching(name).firstMatch
      // A new simulator first explains how to slide over the keys.
      let explained = app.buttons["Continue"].firstMatch
      if !seen(timeout: 5, { key.exists && key.isHittable }, until: { $0 }), explained.exists { explained.tap() }
      XCTAssertTrue(seen({ key.exists && key.isHittable }, until: { $0 }), "the keyboard has no Return: \(app.keyboards.firstMatch.debugDescription)")
      key.tap()
    }

    /// How far down a row the finger lets go. Its upper quarter puts a page above it.
    private enum RowPart: CGFloat {
      case topEdge = 0.14
      case middle = 0.5
    }

    /// A hold that would open the row's menu becomes a drag once the finger moves.
    @MainActor
    private func drag(_ moved: String, to part: RowPart, of target: String, in app: XCUIApplication) {
      XCTAssertTrue(isOnScreen(app, moved) && isOnScreen(app, target), "both rows are on screen")
      let end = element(app, target).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: part.rawValue))
      element(app, moved).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 1.5)
    }

    @MainActor
    private func tap(_ app: XCUIApplication, _ id: String) {
      XCTAssertTrue(seen({ isOnScreen(app, id) }, until: { $0 }), "“\(id)” is not on screen: \(app.debugDescription)")
      element(app, id).tap()
    }

    /// A tap to the right of the last line puts the caret behind the last word.
    @MainActor
    private func placeCaret(atEndOf text: XCUIElement) { text.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.8)).tap() }

    // What is there

    /// Looks until it is right or the time is over, and returns what it saw last, for the failure to say.
    @MainActor
    private func seen<Value>(timeout: TimeInterval = FolioTouchTests.timeout, _ look: () -> Value, until isRight: (Value) -> Bool) -> Value {
      let deadline = Date().addingTimeInterval(timeout)
      while Date() < deadline {
        let value = look()
        if isRight(value) { return value }
        pause(0.25)
      }
      return look()
    }

    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    @MainActor
    private func isOnScreen(_ app: XCUIApplication, _ id: String) -> Bool {
      let element = element(app, id)
      return element.exists && element.isHittable
    }

    /// From one look, since an element that goes between `exists` and `frame` fails the test.
    @MainActor
    private func frame(_ app: XCUIApplication, _ id: String) -> CGRect? { try? element(app, id).snapshot().frame }

    /// Where two rows are once they stand as they should, or where they were last.
    @MainActor
    private func places(of moved: String, and target: String, in app: XCUIApplication, once isRight: (CGRect, CGRect) -> Bool) throws -> (moved: CGRect, target: CGRect) {
      let places = seen(
        { (moved: frame(app, moved), target: frame(app, target)) },
        until: { places in
          guard let moved = places.moved, let target = places.target else { return false }
          return isRight(moved, target)
        })
      return (
        try XCTUnwrap(places.moved, "the row that was dragged is no longer listed; \(state(ofRowMenuIn: app))"),
        try XCTUnwrap(places.target, "the row it was dragged to is no longer listed; \(state(ofRowMenuIn: app))")
      )
    }

    /// A field's or a text's words, and nothing while it is not there.
    @MainActor
    private func words(_ app: XCUIApplication, _ id: String) -> String {
      let element = element(app, id)
      return element.exists ? element.textValue ?? "" : ""
    }

    @MainActor
    private func state(ofRowMenuIn app: XCUIApplication) -> String {
      element(app, LibraryAccessibilityID.menuRename).exists ? "the row's menu is open, so the hold never became a drag" : "no menu is open"
    }

    @MainActor
    private func textsOnScreen(of app: XCUIApplication) -> [String] {
      app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", FolioRow.texts)).allElementsBoundByIndex
        .filter(\.isHittable).map { "“\(($0.textValue ?? "").prefix(40))” at \(Int($0.frame.minY))" }
    }
  }
#endif
