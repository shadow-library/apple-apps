#if os(iOS)
  import XCTest

  nonisolated final class ChatRoundTripUITests: XCTestCase {
    private static let replyTimeout: TimeInterval = 30

    override func setUpWithError() throws {
      continueAfterFailure = false
    }

    @MainActor
    func testShouldSendAgainAfterLeavingForTheLibraryAndComingBack() throws {
      let app = try CompactNavigationUITests.openDemoNovel()
      send("brainstorm please", in: app)
      let allow = app.buttons["shell.consent.allow"].firstMatch
      if allow.waitForExistence(timeout: 10) { allow.tap() }
      XCTAssertTrue(waitForSend(in: app), "The first reply did not finish")

      leaveAndReopen(app)
      send("what should happen next", in: app)
      XCTAssertTrue(waitForSend(in: app), "The composer stayed on Stop after coming back to the novel: \(app.debugDescription)")
      XCTAssertTrue(app.staticTexts["what should happen next"].firstMatch.exists, "The message sent after coming back is not in the transcript")
    }

    @MainActor
    func testShouldFinishAReplyLeftRunningWhileInTheLibrary() throws {
      let app = try CompactNavigationUITests.openDemoNovel()
      send("brainstorm please", in: app)
      let allow = app.buttons["shell.consent.allow"].firstMatch
      if allow.waitForExistence(timeout: 10) { allow.tap() }
      XCTAssertTrue(waitForSend(in: app), "The first reply did not finish")

      send("tell me about Ines", in: app)
      leaveAndReopen(app)
      XCTAssertTrue(waitForSend(in: app), "The reply left running did not settle after coming back: \(app.debugDescription)")
      send("who is the culprit", in: app)
      XCTAssertTrue(waitForSend(in: app), "The composer stayed on Stop after the reply left running: \(app.debugDescription)")
      XCTAssertTrue(app.staticTexts["who is the culprit"].firstMatch.exists)
    }

    @MainActor
    private func leaveAndReopen(_ app: XCUIApplication) {
      CompactNavigationUITests.tap(CompactNavigationUITests.backButton(in: app), in: app)
      XCTAssertTrue(CompactNavigationUITests.waitForAbsence(of: composer(in: app)), "Back from the chat did not leave the novel")
      CompactNavigationUITests.tap(app.staticTexts["The Salt Clock"].firstMatch, in: app)
      XCTAssertTrue(composer(in: app).waitForExistence(timeout: 30))
    }

    @MainActor
    private func composer(in app: XCUIApplication) -> XCUIElement {
      app.descendants(matching: .any)[ChatAccessibilityID.composerMessage]
    }

    @MainActor
    private func send(_ text: String, in app: XCUIApplication) {
      let field = composer(in: app)
      CompactNavigationUITests.tap(field, in: app)
      field.typeText(text)
      CompactNavigationUITests.tap(app.buttons[ChatAccessibilityID.composerSend], in: app)
    }

    @MainActor
    private func waitForSend(in app: XCUIApplication) -> Bool {
      let send = app.buttons[ChatAccessibilityID.composerSend]
      let stop = app.buttons[ChatAccessibilityID.composerStop]
      let deadline = Date().addingTimeInterval(Self.replyTimeout)
      while Date() < deadline {
        if send.exists && !stop.exists { return true }
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
      }
      return false
    }
  }
#endif
