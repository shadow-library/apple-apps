import XCTest

nonisolated final class ChatSurfacesUITests: XCTestCase {
  private static let accessibilitySize = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  @MainActor
  func testShouldShowTheChangesSheetWithItsCloseAndEmptyState() throws {
    let app = try CompactNavigationUITests.openDemoNovel()
    CompactNavigationUITests.tap(app.buttons[ChatAccessibilityID.changesButton], in: app)

    XCTAssertTrue(app.buttons[ChatAccessibilityID.changesClose].waitForExistence(timeout: 20), "The Changes sheet has no Close button: \(app.debugDescription)")
    XCTAssertTrue(app.descendants(matching: .any)[ChatAccessibilityID.changesEmpty].waitForExistence(timeout: 20), "The Changes sheet has no empty state")
    attach(app, "changes-sheet")

    app.buttons[ChatAccessibilityID.changesClose].tap()
    XCTAssertTrue(CompactNavigationUITests.waitForAbsence(of: app.buttons[ChatAccessibilityID.changesClose]), "Close did not dismiss the Changes sheet")
  }

  @MainActor
  func testShouldAskForPermissionStraightAwayWhenMakingThePlan() throws {
    let app = try CompactNavigationUITests.openDemoNovel()
    makeThePlan(in: app)

    XCTAssertTrue(app.buttons["shell.consent.allow"].waitForExistence(timeout: 20), "Make the Plan did not present the consent sheet: \(app.debugDescription)")
    attach(app, "plan-consent")
  }

  @MainActor
  func testShouldKeepTheWaitingTrayInsideTheMarginsAndBelowThePlanCard() throws {
    let app = try CompactNavigationUITests.openDemoNovel()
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
    let app = try CompactNavigationUITests.openDemoNovel()
    expectComposerFits(in: app)
    let prose = app.descendants(matching: .any)[ChatAccessibilityID.composerProseEdits]
    XCTAssertLessThan(prose.frame.height, 60, "Edit prose wraps over several lines: \(prose.frame)")
    attach(app, "composer-default")
  }

  @MainActor
  func testShouldFitTheComposerControlsInTheWindowAtTheLargestAccessibilitySize() throws {
    let app = try CompactNavigationUITests.openDemoNovel(extraArguments: Self.accessibilitySize)
    expectComposerFits(in: app)
    attach(app, "composer-accessibility")
  }

  @MainActor
  private func makeThePlan(in app: XCUIApplication) {
    CompactNavigationUITests.tap(app.buttons[ChatAccessibilityID.planStartChip], in: app)
    CompactNavigationUITests.tap(app.buttons[ChatAccessibilityID.planStartMake], in: app)
  }

  @MainActor
  private func expectComposerFits(in app: XCUIApplication) {
    let window = app.windows.firstMatch.frame
    let panel = app.descendants(matching: .any)[ChatAccessibilityID.composerPanel]
    XCTAssertTrue(panel.waitForExistence(timeout: 20))
    for id in [ChatAccessibilityID.composerMode, ChatAccessibilityID.composerProseEdits, ChatAccessibilityID.composerSend] {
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
