#if os(iOS)
  import ShadowCore
  import XCTest

  nonisolated final class CompactNavigationUITests: XCTestCase {
    private static let novel = "The Salt Clock"

    override func setUpWithError() throws {
      continueAfterFailure = false
    }

    @MainActor
    func testShouldStayInTheNovelWhenGoingBackFromAChapter() throws {
      let app = try Self.openDemoNovel()
      Self.tap(app.buttons[NavigationAccessibilityID.compactChapters], in: app)
      Self.tap(app.buttons[ChapterAccessibilityID.chapterRow(1)], in: app)
      XCTAssertTrue(Self.waitForAbsence(of: app.buttons[ChapterAccessibilityID.chapterRow(1)]), "The chapter did not open")

      Self.tap(Self.backButton(in: app), in: app)
      Self.expectSettled(app.buttons[ChapterAccessibilityID.chapterRow(1)], in: app, "Back from a chapter left the chapter list")

      Self.tap(Self.backButton(in: app), in: app)
      Self.expectSettled(app.descendants(matching: .any)[ChatAccessibilityID.composerMessage], in: app, "Back from the chapter list left the chat")
      XCTAssertTrue(app.buttons[NavigationAccessibilityID.compactChapters].exists)
    }

    @MainActor
    func testShouldStayInTheNovelWhenSwipingBackFromAChapter() throws {
      let app = try Self.openDemoNovel()
      Self.tap(app.buttons[NavigationAccessibilityID.compactChapters], in: app)
      Self.tap(app.buttons[ChapterAccessibilityID.chapterRow(1)], in: app)
      XCTAssertTrue(Self.waitForAbsence(of: app.buttons[ChapterAccessibilityID.chapterRow(1)]), "The chapter did not open")

      let window = app.windows.firstMatch
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)), withVelocity: .default, thenHoldForDuration: 0.1)
      Self.expectSettled(app.buttons[ChapterAccessibilityID.chapterRow(1)], in: app, "Swiping back from a chapter left the chapter list")
    }

    @MainActor
    func testShouldComeBackToTheChatFromWaitingOnYouAndFromMore() throws {
      let app = try Self.openDemoNovel()
      let composer = app.descendants(matching: .any)[ChatAccessibilityID.composerMessage]
      Self.tap(app.buttons[NavigationAccessibilityID.compactWaiting], in: app)
      XCTAssertTrue(Self.waitForAbsence(of: composer), "Waiting on you did not open")
      Self.tap(Self.backButton(in: app), in: app)
      Self.expectSettled(composer, in: app, "Back from Waiting on you left the chat")

      Self.tap(app.buttons[NavigationAccessibilityID.compactMore], in: app)
      Self.tap(app.buttons[NavigationAccessibilityID.compactMoreStoryBible], in: app)
      XCTAssertTrue(Self.waitForAbsence(of: composer), "Story Bible did not open")
      Self.tap(Self.backButton(in: app), in: app)
      Self.expectSettled(composer, in: app, "Back from Story Bible left the chat")
    }

    @MainActor
    func testShouldLeaveForTheLibraryOnlyFromTheChatAndOpenTheNovelAgain() throws {
      let app = try Self.openDemoNovel()
      let composer = app.descendants(matching: .any)[ChatAccessibilityID.composerMessage]
      Self.tap(Self.backButton(in: app), in: app)
      XCTAssertTrue(Self.waitForAbsence(of: composer), "Back from the chat did not leave the novel")
      XCTAssertTrue(app.staticTexts[Self.novel].firstMatch.waitForExistence(timeout: 10))

      Self.tap(app.staticTexts[Self.novel].firstMatch, in: app)
      Self.expectSettled(composer, in: app, "The novel did not open again from the library")
    }

    @MainActor
    static func openDemoNovel(extraArguments: [String] = []) throws -> XCUIApplication {
      try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Compact navigation is the iPhone's layout")
      let app = XCUIApplication()
      app.launchArguments = ["-ShadowDemo", "YES", "-ShadowUITest", "YES"] + extraArguments
      app.launch()
      XCTAssertTrue(app.otherElements[ShellAccessibilityID.demoBanner.id].waitForExistence(timeout: 40))
      tap(app.staticTexts[novel].firstMatch, in: app)
      XCTAssertTrue(app.descendants(matching: .any)[ChatAccessibilityID.composerMessage].waitForExistence(timeout: 30), "The novel did not open on its chat")
      return app
    }

    @MainActor
    static func backButton(in app: XCUIApplication) -> XCUIElement {
      app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
    }

    @MainActor
    static func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
      XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element) did not appear in \(app.debugDescription)", file: file, line: line)
      element.tap()
    }

    /// SwiftUI reported the stray pop a moment after the pop itself, so the place is checked again once that moment has passed.
    @MainActor
    static func expectSettled(_ element: XCUIElement, in app: XCUIApplication, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
      XCTAssertTrue(element.waitForExistence(timeout: 10), message, file: file, line: line)
      RunLoop.current.run(until: Date().addingTimeInterval(1.5))
      XCTAssertTrue(element.exists, "\(message) after a moment: \(app.debugDescription)", file: file, line: line)
    }

    @MainActor
    static func waitForAbsence(of element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
      let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
      return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }
  }
#endif
