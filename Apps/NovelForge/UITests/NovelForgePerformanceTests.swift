#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  /// Budgets from the QA audit's iPhone simulator measurements of the Debug build; none of them says anything about a device.
  nonisolated final class NovelForgePerformanceTests: XCTestCase {
    private static let timeout: TimeInterval = 90
    private static let footprintBudget = 100.0
    private static let rounds = 20
    private static let demoReplyOpening = "Three directions for the middle of the book"
    /// QA-141: an idle app once kept XCUITest waiting about 60 s for quiescence on a tap.
    private static let stall: TimeInterval = 20

    @MainActor
    override func setUp() async throws {
      try PerformanceProbe.requireRun()
      continueAfterFailure = false
      executionTimeAllowance = 1_800
    }

    /// XCTest returns no metric value to the test, so the 3.0 s first-frame budget is read from the "AppLaunch" average this prints.
    @MainActor
    func testShouldRecordTheLaunchToTheFirstFrame() throws {
      let app = try application()
      let options = XCTMeasureOptions()
      options.iterationCount = 5
      measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) { app.launch() }
    }

    /// The keyboard covers the chat's bottom bar, so each round visits Chapters before it types and then leaves for the library.
    @MainActor
    func testShouldStayWithinItsFootprintAfterManyChatRounds() throws {
      let app = try application("-ShadowDemo")
      app.launch()
      XCTAssertTrue(element(app, ShellAccessibilityID.demoBanner.id).waitForExistence(timeout: Self.timeout), "the demo opens")
      let novel = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", LibraryAccessibilityID.novelRowBase + ".row.")).firstMatch
      XCTAssertTrue(novel.waitForExistence(timeout: Self.timeout), "the sample novel is listed")

      var replies: [Double] = []
      var stalls = 0
      for round in 1...Self.rounds {
        stalls += tap(app, novel, "round-\(round)-novel")
        stalls += tap(app, element(app, NavigationAccessibilityID.compactChapters), "round-\(round)-chapters")
        stalls += tap(app, backButton(app), "round-\(round)-back-to-chat")
        let message = element(app, ChatAccessibilityID.composerMessage)
        stalls += tap(app, message, "round-\(round)-composer")
        message.typeText("brainstorm please \(round)")
        let start = ProcessInfo.processInfo.systemUptime
        stalls += tap(app, element(app, ChatAccessibilityID.composerSend), "round-\(round)-send")
        if round == 1 {
          let allow = element(app, ShellAccessibilityID.consentAllow.id)
          if allow.waitForExistence(timeout: 10) { allow.tap() }
        }
        waitForReply(app, to: "brainstorm please \(round)")
        replies.append(ProcessInfo.processInfo.systemUptime - start)
        stalls += tap(app, backButton(app), "round-\(round)-back-to-library")
      }
      XCTAssertEqual(app.state, .runningForeground)
      print("PERF novelforge.chat.reply-seconds: \(replies.map { String(format: "%.1f", $0) }.joined(separator: ", ")); stalled taps (QA-141): \(stalls)")
      let footprint = try PerformanceProbe.footprintMegabytes(ofApp: "NovelForge")
      PerformanceProbe.check("novelforge.chat.footprint", [footprint], below: Self.footprintBudget, unit: "MB", in: self)
    }

    @MainActor
    private func application(_ extra: String...) throws -> XCUIApplication {
      let launch = UITestLaunch()
      let app = XCUIApplication()
      app.launchArguments = try launch.arguments(runID: nil) + extra
      app.launchEnvironment = launch.environment(merging: app.launchEnvironment)
      return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    @MainActor
    private func backButton(_ app: XCUIApplication) -> XCUIElement { app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch }

    /// A stalled tap attaches what was on screen, which the audit's process samples could not show.
    @MainActor
    private func tap(_ app: XCUIApplication, _ target: XCUIElement, _ name: String) -> Int {
      XCTAssertTrue(target.waitForExistence(timeout: Self.timeout), name)
      let seconds = PerformanceProbe.seconds { target.tap() }
      guard seconds > Self.stall else { return 0 }
      print("PERF novelforge.stall \(name): \(String(format: "%.1f", seconds)) s")
      for attachment in [XCTAttachment(string: app.debugDescription), XCTAttachment(screenshot: app.screenshot())] {
        attachment.name = "stall-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
      }
      return 1
    }

    /// Send is back both before a reply starts and after it ends, so the reply itself must be under this round's message. The demo's reply can end while the
    /// send tap still waits for idle, so Stop cannot be relied on to be seen.
    @MainActor
    private func waitForReply(_ app: XCUIApplication, to message: String) {
      let sent = app.staticTexts[message].firstMatch
      let replies = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", Self.demoReplyOpening))
      let deadline = Date().addingTimeInterval(Self.timeout)
      while Date() < deadline {
        let settled = element(app, ChatAccessibilityID.composerSend).exists && !element(app, ChatAccessibilityID.composerStop).exists
        if settled, sent.exists, replies.allElementsBoundByIndex.contains(where: { $0.frame.minY >= sent.frame.maxY }) { return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
      }
      XCTFail("no reply arrived under “\(message)”")
    }
  }
#endif
