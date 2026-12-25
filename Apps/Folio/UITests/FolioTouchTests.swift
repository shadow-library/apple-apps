#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  /// What nothing but iOS itself can answer, one question to a test. Plain XCTest rather than flows, which run only under `mise run uitest`: CI runs these, on whichever
  /// iPhone or iPad it has.
  nonisolated final class FolioTouchTests: XCTestCase {
    private static let timeout: TimeInterval = 20
    private static let launchTimeout: TimeInterval = 90

    // Synchronous, both of them: after a failure in a test whose setup is not, XCTest starts the runner anew.

    override func setUpWithError() throws {
      continueAfterFailure = false
      try MainActor.assumeIsolated {
        try UITestEnvironment.current.requireDefaultContentSize()
        // Held upright an iPad lays its sidebar over the page.
        if UITestDevice.current.kind == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
      }
    }

    override func tearDownWithError() throws {
      MainActor.assumeIsolated { if UITestDevice.current.kind == .pad { XCUIDevice.shared.orientation = .portrait } }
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
      let isMoved = drag(shopping, to: .above, of: trip, in: app) { stands(shopping, above: trip, in: app) }
      XCTAssertTrue(isMoved, "Shopping List was let go above Trip Plan; \(places(of: shopping, and: trip, in: app))")
    }

    /// Only a page with subpages has the arrow, and only a page inside another goes when that one is closed.
    @MainActor
    func testShouldMoveADraggedPageIntoAnother() throws {
      let (trip, shopping) = (FolioRow.outline(Seeded.page("trip-plan")), FolioRow.outline(Seeded.page("shopping-list")))
      let arrow = FolioRow.expand(Seeded.page("trip-plan"))
      let app = try launch(FolioFlows.workspace, showing: shopping)
      XCTAssertFalse(element(app, arrow).exists, "Trip Plan has no subpages yet")
      let isMoved = drag(shopping, to: .middle, of: trip, in: app) { element(app, arrow).exists }
      XCTAssertTrue(isMoved, "Shopping List was let go on Trip Plan; \(places(of: shopping, and: trip, in: app))")
      XCTAssertTrue(seen({ isOnScreen(app, shopping) }, until: { $0 }), "Trip Plan opens to show what was put into it")
      tap(app, arrow)
      XCTAssertFalse(seen({ element(app, shopping).exists }, until: { !$0 }), "Trip Plan was closed over Shopping List; \(places(of: shopping, and: trip, in: app))")
    }

    @MainActor
    func testShouldAddADraggedPageToTheFavorites() throws {
      let (home, shopping) = (FolioRow.favorite(Seeded.page("home")), FolioRow.outline(Seeded.page("shopping-list")))
      let added = FolioRow.favorite(Seeded.page("shopping-list"))
      let app = try launch(FolioFlows.workspace, showing: shopping)
      let isAdded = drag(shopping, to: .above, of: home, in: app) { stands(added, above: home, in: app) }
      XCTAssertTrue(isAdded, "Shopping List was let go above Home in the favorites; \(places(of: added, and: home, in: app))")
    }

    /// Favorites are moved by the list itself. When this passes and the others do not, the gesture is right and the rows get no drop.
    @MainActor
    func testShouldMoveADraggedFavoriteBesideAnother() throws {
      let (home, garden) = (FolioRow.favorite(Seeded.page("home")), FolioRow.favorite(Seeded.page("garden-redesign")))
      let app = try launch(FolioFlows.workspace, showing: garden)
      let isMoved = drag(garden, to: .above, of: home, in: app) { stands(garden, above: home, in: app) }
      XCTAssertTrue(isMoved, "Garden Redesign was let go above Home; \(places(of: garden, and: home, in: app))")
    }

    // A long page

    /// The end of the page would stop a scroll to its last heading, wherever it was meant to go. Below this one there is more than a screen.
    @MainActor
    func testShouldShowAHeadingFarDownAtTheTopWhenItIsChosenInTheOutline() throws {
      let app = try openLongPage()
      let heading = Self.longPageBlock("roof")
      // The page may still have it open from the last time.
      if !seen(timeout: 3, { isOnScreen(app, FolioRow.heading(heading)) }, until: { $0 }) { openOutline(app) }
      tap(app, FolioRow.heading(heading))
      let top = app.windows.firstMatch.frame.height / 4
      let isAtTheTop = seen({ isTextInSight(app, FolioRow.text(heading)) && (frame(app, FolioRow.text(heading))?.minY ?? .infinity) < top }, until: { $0 })
      XCTAssertTrue(isAtTheTop, "“Roof” was chosen and belongs above \(Int(top)); \(whereabouts(of: FolioRow.text(heading), in: app))")
      placeCaret(atEndOf: element(app, FolioRow.text(heading)))
      app.typeText("s")
      let text = seen({ words(app, FolioRow.text(heading)) }, until: { $0 == "Roofs" })
      XCTAssertEqual(text, "Roofs", "nothing lies over the heading, so a tap reaches it; \(whereabouts(of: FolioRow.text(heading), in: app))")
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

    /// A narrow window has it in the page's menu, a wide one in the bar.
    @MainActor
    private func openOutline(_ app: XCUIApplication) {
      guard !element(app, PageAccessibilityID.outlineToggle).exists else { return tap(app, PageAccessibilityID.outlineToggle) }
      tap(app, PageAccessibilityID.options)
      // A menu higher than the screen scrolls inside itself.
      for _ in 0..<4 where !seen(timeout: 3, { isOnScreen(app, PageAccessibilityID.optionsOutline) }, until: { $0 }) {
        app.collectionViews.allElementsBoundByIndex.last?.swipeUp()
      }
      tap(app, PageAccessibilityID.optionsOutline)
    }

    @MainActor
    private func launch(_ launch: UITestLaunch, showing row: String) throws -> XCUIApplication {
      let app = try launch.application(runID: nil)
      app.launch()
      // iOS may bring back the page the test before ended on.
      let (sidebar, back) = (app.buttons["Show Sidebar"].firstMatch, app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch)
      _ = seen(timeout: Self.launchTimeout, { isOnScreen(app, row) || sidebar.exists || back.exists }, until: { $0 })
      if !isOnScreen(app, row), sidebar.exists { sidebar.tap() }
      if !isOnScreen(app, row), UITestDevice.current.kind == .phone, back.exists {
        back.tap()
        // The page it was brought back to is now among the recent ones, which stand above the others.
        for _ in 0..<4 where !seen(timeout: 3, { isOnScreen(app, row) }, until: { $0 }) { app.swipeUp() }
      }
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
      let text = FolioRow.text(Self.longPageBlock("intro"))
      XCTAssertTrue(seen({ isTextInSight(app, text) }, until: { $0 }), "the page shows its first text; \(whereabouts(of: text, in: app))")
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
      XCTAssertFalse(isTextInSight(app, text), "the text left the screen; \(whereabouts(of: text, in: app))")
      for _ in 0..<15 where !isTextInSight(app, text) { app.swipeDown() }
      XCTAssertTrue(isTextInSight(app, text), "the text is back; \(whereabouts(of: text, in: app))")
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

    /// Where on a row the finger lets go, in points from its middle, since a row's identifier may stand for its label or for its cell. What is let go in the upper
    /// quarter of its 44 points goes above it.
    private enum RowPart: CGFloat {
      case above = -15
      case middle = 0
    }

    /// False when it is not done in the end. A row's menu opens after a hold too, which can swallow a drag made by a machine, so it is tried with different holds.
    @MainActor
    private func drag(_ moved: String, to part: RowPart, of target: String, in app: XCUIApplication, until isDone: () -> Bool) -> Bool {
      let holds: [(seconds: TimeInterval, pace: XCUIGestureVelocity)] = [(0.6, .default), (1, .slow), (0.5, .fast)]
      for hold in holds {
        closeRowMenu(in: app)
        XCTAssertTrue(seen({ isOnScreen(app, moved) && isOnScreen(app, target) }, until: { $0 }), "both rows are on screen; \(places(of: moved, and: target, in: app))")
        let end = element(app, target).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).withOffset(CGVector(dx: 0, dy: part.rawValue))
        element(app, moved).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
          .press(forDuration: hold.seconds, thenDragTo: end, withVelocity: hold.pace, thenHoldForDuration: 1.5)
        if seen(timeout: 6, isDone, until: { $0 }) { return true }
      }
      return false
    }

    /// A tap beside the menu closes it and goes no further.
    @MainActor
    private func closeRowMenu(in app: XCUIApplication) {
      let item = element(app, LibraryAccessibilityID.menuRename)
      guard item.exists else { return }
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: item.frame.midY < app.frame.midY ? 0.9 : 0.15)).tap()
      _ = seen({ item.exists }, until: { !$0 })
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

    /// By its place, since `isHittable` can say no of a text view in plain sight, whose paragraphs are elements of their own.
    @MainActor
    private func isTextInSight(_ app: XCUIApplication, _ id: String) -> Bool {
      guard let text = frame(app, id), !text.isInfinite, !text.isEmpty else { return false }
      return pageArea(of: app).contains(CGPoint(x: text.minX + 1, y: text.minY + min(text.height / 2, 12)))
    }

    /// The window below the buttons of the page's bar and above the keyboard, and nothing when the page has no such button. The frames of the bars do not tell: on an
    /// iPad one of those over the texts ends lower than the page begins.
    @MainActor
    private func pageArea(of app: XCUIApplication) -> CGRect {
      guard let button = frame(app, PageAccessibilityID.options) else { return .null }
      let window = app.windows.firstMatch.frame
      let keys = try? app.keyboards.firstMatch.snapshot().frame
      // An iPhone can have its bars beside the page.
      let top = button.maxY < window.height / 4 ? button.maxY : window.minY
      let bottom = keys.flatMap { $0.isEmpty ? nil : $0.minY } ?? window.maxY
      return CGRect(x: window.minX, y: top, width: window.width, height: max(bottom - top, 0))
    }

    /// From one look, since an element that goes between `exists` and `frame` fails the test.
    @MainActor
    private func frame(_ app: XCUIApplication, _ id: String) -> CGRect? { try? element(app, id).snapshot().frame }

    @MainActor
    private func stands(_ upper: String, above lower: String, in app: XCUIApplication) -> Bool {
      guard let upper = frame(app, upper), let lower = frame(app, lower) else { return false }
      return upper.minY < lower.minY
    }

    @MainActor
    private func places(of moved: String, and target: String, in app: XCUIApplication) -> String {
      let (from, to) = (frame(app, moved).map { "at \($0)" } ?? "not listed", frame(app, target).map { "at \($0)" } ?? "not listed")
      let menu = element(app, LibraryAccessibilityID.menuRename).exists ? "the row's menu is open, so the hold never became a drag" : "no menu is open"
      return "it is \(from), the row it was dragged to \(to), and \(menu)"
    }

    /// A field's or a text's words, and nothing while it is not there.
    @MainActor
    private func words(_ app: XCUIApplication, _ id: String) -> String {
      let element = element(app, id)
      return element.exists ? element.textValue ?? "" : ""
    }

    /// All that tells why a text is not where it should be, on one line, since CI's log keeps only the first.
    @MainActor
    private func whereabouts(of id: String, in app: XCUIApplication) -> String {
      let texts = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", FolioRow.texts)).allElementsBoundByIndex
        .prefix(12).compactMap { try? $0.snapshot() }.map { "“\(($0.value as? String ?? "").prefix(24))” at \($0.frame.minY)" }
      let area = pageArea(of: app)
      let place = frame(app, id).map { "at \($0) of \(area.isNull ? "a page whose bar has no options button" : "\(area)")" } ?? "nowhere"
      let bars = app.navigationBars.allElementsBoundByIndex.compactMap { try? $0.snapshot() }.map { "“\($0.identifier)” \($0.frame)" }.joined(separator: ", ")
      let failure = element(app, PageAccessibilityID.textFailure).exists ? "; the page says that its text could not be loaded" : ""
      return "it is \(place), the bars are \(bars), and the page's texts are \(texts.isEmpty ? "none" : texts.joined(separator: ", "))\(failure)"
    }
  }
#endif
