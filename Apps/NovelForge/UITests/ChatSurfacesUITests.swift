#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class ChatSurfacesUITests: XCTestCase {
    private static let accessibilitySize = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    override func setUpWithError() throws {
      continueAfterFailure = false
    }

    @MainActor
    func testShouldAskForPermissionStraightAwayWhenMakingThePlan() throws {
      let app = try Self.openDemoNovel()
      makeThePlan(in: app)

      XCTAssertTrue(app.buttons["shell.consent.allow"].waitForExistence(timeout: 20), "Make the Plan did not present the consent sheet: \(app.debugDescription)")
      attach(app, "plan-consent")
    }

    @MainActor
    func testShouldInsetTheNewNovelFormOnceFromTheScreenEdges() throws {
      try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Compact navigation is the iPhone's layout")
      let app = XCUIApplication()
      app.launchArguments = ["-ShadowDemo", "YES", "-ShadowUITest", "YES"]
      app.launch()
      XCTAssertTrue(app.otherElements[ShellAccessibilityID.demoBanner.id].waitForExistence(timeout: 40))
      Self.tap(app.buttons[LibraryAccessibilityID.sidebarNewNovel], in: app)

      let title = app.descendants(matching: .any)[LibraryAccessibilityID.novelFormTitle]
      let notes = app.descendants(matching: .any)[LibraryAccessibilityID.novelFormNotes]
      XCTAssertTrue(title.waitForExistence(timeout: 20), "The new novel form did not open")
      XCTAssertTrue(notes.waitForExistence(timeout: 20), "The form shows no notes field")
      XCTAssertGreaterThanOrEqual(title.frame.minX, 16, "The title field touches the left edge: \(title.frame)")
      XCTAssertLessThan(title.frame.minX, 32, "The title field is inset twice: \(title.frame)")
      XCTAssertLessThan(notes.frame.minX, 44, "The notes field is inset twice: \(notes.frame)")
      attach(app, "new-novel-form")
    }

    @MainActor
    func testShouldInsetTheConsentSheetContentFromTheScreenEdges() throws {
      let app = try Self.openDemoNovel()
      makeThePlan(in: app)
      let allow = app.buttons["shell.consent.allow"]
      XCTAssertTrue(allow.waitForExistence(timeout: 20), "Make the Plan did not present the consent sheet")

      let window = app.windows.firstMatch.frame
      let content = app.descendants(matching: .any)[ShellAccessibilityID.consentContent.id]
      XCTAssertTrue(content.waitForExistence(timeout: 10), "The consent sheet has no content container")
      XCTAssertGreaterThanOrEqual(content.frame.minX, 16, "The consent content touches the left edge: \(content.frame)")
      XCTAssertLessThan(content.frame.minX, 32, "The consent content is inset twice: \(content.frame)")
      XCTAssertLessThanOrEqual(content.frame.maxX, window.maxX - 16, "The consent content touches the right edge: \(content.frame)")
    }

    @MainActor
    func testShouldKeepTheWaitingTrayInsideTheMarginsAndBelowThePlanCard() throws {
      let app = try Self.openDemoNovel()
      makeThePlan(in: app)
      let allow = app.buttons["shell.consent.allow"]
      XCTAssertTrue(allow.waitForExistence(timeout: 20), "Make the Plan did not present the consent sheet")
      allow.tap()

      let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "novelforge.chat.plan-start.card.row.")).firstMatch
      XCTAssertTrue(card.waitForExistence(timeout: 90), "The plan card never appeared: \(app.debugDescription)")
      let tray = app.descendants(matching: .any)[ChatAccessibilityID.trayPanel]
      XCTAssertTrue(tray.waitForExistence(timeout: 20), "The Waiting on you tray did not appear")

      let window = app.windows.firstMatch.frame
      XCTAssertGreaterThanOrEqual(tray.frame.minX, 8, "The tray touches the left edge: \(tray.frame) in \(window)")
      XCTAssertLessThanOrEqual(tray.frame.maxX, window.maxX - 8, "The tray touches the right edge: \(tray.frame) in \(window)")

      app.swipeUp()
      app.swipeUp()
      RunLoop.current.run(until: Date().addingTimeInterval(1))
      XCTAssertLessThanOrEqual(card.frame.maxY, tray.frame.minY + 1, "The tray covers the plan card: card \(card.frame), tray \(tray.frame)")
      attach(app, "tray-over-plan")

      app.buttons[ChatAccessibilityID.trayHide].tap()
      XCTAssertTrue(app.buttons[ChatAccessibilityID.trayShow].waitForExistence(timeout: 10), "Hide did not collapse the tray")
      attach(app, "tray-collapsed")
    }

    @MainActor
    func testShouldFitTheComposerControlsInTheWindowAtDefaultSize() throws {
      try UITestEnvironment.current.requireDefaultContentSize()
      let app = try Self.openDemoNovel()
      expectComposerFits(in: app, showing: [ChatAccessibilityID.composerMode, ChatAccessibilityID.composerProseEdits, ChatAccessibilityID.composerSend])
      let prose = app.descendants(matching: .any)[ChatAccessibilityID.composerProseEdits]
      XCTAssertLessThan(prose.frame.height, 60, "Edit prose wraps over several lines: \(prose.frame)")
      attach(app, "composer-default")
    }

    @MainActor
    func testShouldFitTheComposerControlsInTheWindowAtTheLargestAccessibilitySize() throws {
      let app = try Self.openDemoNovel(extraArguments: Self.accessibilitySize)
      expectComposerFits(in: app, showing: [ChatAccessibilityID.composerOptions, ChatAccessibilityID.composerSend])
      attach(app, "composer-accessibility")
    }

    @MainActor
    private static func openDemoNovel(extraArguments: [String] = []) throws -> XCUIApplication {
      try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Compact navigation is the iPhone's layout")
      let app = XCUIApplication()
      app.launchArguments = ["-ShadowDemo", "YES", "-ShadowUITest", "YES"] + extraArguments
      app.launch()
      XCTAssertTrue(app.otherElements[ShellAccessibilityID.demoBanner.id].waitForExistence(timeout: 40))
      let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", LibraryAccessibilityID.novelRowBase + ".row.")).firstMatch
      tap(row, in: app)
      XCTAssertTrue(app.descendants(matching: .any)[ChatAccessibilityID.composerMessage].waitForExistence(timeout: 30), "The novel did not open on its chat")
      return app
    }

    @MainActor
    private static func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
      XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element) did not appear in \(app.debugDescription)", file: file, line: line)
      element.tap()
    }

    @MainActor
    private func makeThePlan(in app: XCUIApplication) {
      Self.tap(app.buttons[ChatAccessibilityID.planStartChip], in: app)
      Self.tap(app.buttons[ChatAccessibilityID.planStartMake], in: app)
    }

    @MainActor
    private func expectComposerFits(in app: XCUIApplication, showing controls: [String]) {
      let window = app.windows.firstMatch.frame
      let panel = app.descendants(matching: .any)[ChatAccessibilityID.composerPanel]
      XCTAssertTrue(panel.waitForExistence(timeout: 20))
      for id in controls {
        let element = app.descendants(matching: .any)[id]
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(id) is missing")
        XCTAssertTrue(window.contains(element.frame), "\(id) \(element.frame) lies outside the window \(window)")
      }
      let options = app.descendants(matching: .any)[ChatAccessibilityID.composerReplyOptions]
      if options.exists { XCTAssertTrue(window.contains(options.frame), "Reply options \(options.frame) lie outside the window \(window)") }
      XCTAssertTrue(window.contains(panel.frame), "The composer \(panel.frame) lies outside the window \(window)")
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
  }
#endif
