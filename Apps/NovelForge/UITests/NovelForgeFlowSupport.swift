#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  enum NovelForgeFlows {
    static let app = "NovelForge"
    static let fresh = UITestLaunch(scenario: "fresh")
    static let drafted = UITestLaunch(scenario: "drafted-chapter")
    static let novelRowPrefix = LibraryAccessibilityID.novelRowBase + ".row."
    static let replyTimeout: TimeInterval = 60
    static let generationTimeout: TimeInterval = 180

    /// The flows walk the compact stack, which is the iPhone's layout; iPad's three columns are `PadLibraryUITests`'.
    @MainActor
    static func requirePhone() throws {
      try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The Novel Forge flows walk the iPhone's compact navigation")
    }
  }

  extension FlowContext {
    static let negativeTimeout: TimeInterval = 8
    /// SwiftUI reported the stray pop of QA-003 a moment after the pop itself, so a place is checked again once that moment has passed.
    static let settleTime: TimeInterval = 1.5

    func exists(_ identifier: String) -> Bool { element(identifier).exists }

    func waitUntil(_ description: String, timeout: TimeInterval = FlowContext.defaultTimeout, file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool)
      throws
    {
      let deadline = Date().addingTimeInterval(timeout)
      while Date() < deadline {
        if condition() { return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
      }
      guard condition() else { throw FlowExpectationFailure("Timed out after \(Int(timeout)) s waiting for \(description)", file: file, line: line) }
    }

    func requirePresent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try waitUntil("“\(identifier)” to be present (\(reason))", file: file, line: line) { self.exists(identifier) }
    }

    func requireAbsent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try waitUntil("“\(identifier)” to be absent (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) { !self.exists(identifier) }
    }

    /// Present now and still present after the settle time.
    func requireSettled(on identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try requirePresent(identifier, because: reason, file: file, line: line)
      RunLoop.current.run(until: Date().addingTimeInterval(Self.settleTime))
      guard exists(identifier) else { throw FlowExpectationFailure("“\(identifier)” went away a moment later (\(reason))", file: file, line: line) }
    }

    func first(withPrefix prefix: String) -> XCUIElement {
      app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    func requireFirst(withPrefix prefix: String, because reason: String, timeout: TimeInterval = FlowContext.defaultTimeout, file: StaticString = #filePath, line: UInt = #line)
      throws -> XCUIElement
    {
      let element = first(withPrefix: prefix)
      try waitUntil("an element whose id starts with “\(prefix)” (\(reason))", timeout: timeout, file: file, line: line) { element.exists }
      return element
    }

    func tapFirst(withPrefix prefix: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
      let element = try requireFirst(withPrefix: prefix, because: reason, file: file, line: line)
      try waitUntil("“\(element.identifier)” to be hittable", file: file, line: line) { element.isHittable }
      element.tap()
    }

    var backButton: XCUIElement { app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch }

    func goBack(file: StaticString = #filePath, line: UInt = #line) throws {
      guard backButton.waitForExistence(timeout: 10) else { throw FlowExpectationFailure("No back button is on screen", file: file, line: line) }
      backButton.tap()
    }

    func openNovel(file: StaticString = #filePath, line: UInt = #line) throws {
      try tapFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel", file: file, line: line)
      try waitFor(ChatAccessibilityID.composerMessage, file: file, line: line)
    }

    func openChapter(_ chapter: Int, file: StaticString = #filePath, line: UInt = #line) throws {
      try tap(NavigationAccessibilityID.compactChapters, file: file, line: line)
      try tap(ChapterAccessibilityID.chapterRow(chapter), file: file, line: line)
      try waitForAbsence(ChapterAccessibilityID.chapterRow(chapter), file: file, line: line)
    }

    func send(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try type(text, into: ChatAccessibilityID.composerMessage, file: file, line: line)
      try tap(ChatAccessibilityID.composerSend, file: file, line: line)
    }

    /// The composer offers Send again, and no Stop, once the reply has settled.
    func waitForReplyToSettle(_ reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try waitUntil("the composer to offer Send again (\(reason))", timeout: NovelForgeFlows.replyTimeout, file: file, line: line) {
        self.exists(ChatAccessibilityID.composerSend) && !self.exists(ChatAccessibilityID.composerStop)
      }
    }

    func allowConsentIfAsked() {
      let allow = element(ShellAccessibilityID.consentAllow.id)
      if allow.waitForExistence(timeout: 10) { allow.tap() }
    }

    /// The save sheet is the system's document picker, found by the identifier of its navigation bar: it opens while the app keeps running (QA-001 crashed
    /// it) and closes on a swipe down, back to the app.
    func dismissSystemSaveSheet(file: StaticString = #filePath, line: UInt = #line) throws {
      let picker = app.navigationBars[Self.documentPickerBar]
      guard picker.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("The system's save sheet did not open", file: file, line: line) }
      guard app.state == .runningForeground else { throw FlowExpectationFailure("Novel Forge stopped when the save sheet opened", file: file, line: line) }
      let window = app.windows.firstMatch
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)), withVelocity: .fast, thenHoldForDuration: 0.1)
      guard picker.waitForNonExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("The system's save sheet did not close", file: file, line: line) }
    }

    static let documentPickerBar = "FullDocumentManagerViewControllerNavigationBar"

    func enterDemo(file: StaticString = #filePath, line: UInt = #line) throws {
      try tap(LibraryAccessibilityID.welcomeTryDemo, file: file, line: line)
      try waitFor(ShellAccessibilityID.demoBanner.id, timeout: 60, file: file, line: line)
    }
  }
#endif
