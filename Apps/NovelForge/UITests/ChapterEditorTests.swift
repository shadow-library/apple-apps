#if os(iOS)
  import ShadowCore
  import XCTest

  nonisolated final class ChapterEditorTests: XCTestCase {
    private static let generationTimeout: TimeInterval = 180

    override func setUp() {
      continueAfterFailure = false
    }

    @MainActor
    func testShouldKeepTypingInTheChapterEditorThroughAnAutosave() throws {
      let app = try CompactNavigationUITests.openDemoNovel()
      tap(app, app.buttons[NavigationAccessibilityID.compactChapters])
      tap(app, element(app, ChapterAccessibilityID.chapterRow(1)))
      XCTAssertTrue(element(app, ChapterAccessibilityID.readerAwaitingDraft).waitForExistence(timeout: 30), "A planned chapter is not shown as waiting for its draft")

      tap(app, app.buttons[ChapterAccessibilityID.generate])
      tap(app, app.buttons.matching(identifier: ChapterAccessibilityID.generationConfirm).firstMatch)
      tap(app, app.buttons.matching(identifier: ShellAccessibilityID.consentAllow.rawValue).firstMatch)
      XCTAssertTrue(app.buttons[ChapterAccessibilityID.approve].waitForExistence(timeout: Self.generationTimeout), "The draft did not arrive")
      tap(app, app.buttons[ChapterAccessibilityID.readerEdit])

      let title = element(app, ChapterAccessibilityID.editorTitle)
      tap(app, title)
      requireTyping(app, into: title, "ABCDEFGHIJ", then: "KLMNOPQRST")

      let body = element(app, ChapterAccessibilityID.editorBody)
      XCTAssertTrue(body.waitForExistence(timeout: 30))
      body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 24)).tap()
      requireTyping(app, into: body, "abcdefghijklmnopqrst", then: "uvwxyz")

      tap(app, app.buttons[ChapterAccessibilityID.editorDone])
      XCTAssertTrue(app.buttons[ChapterAccessibilityID.readerEdit].waitForExistence(timeout: 30), "Done did not return to the chapter")
    }

    @MainActor
    private func requireTyping(_ app: XCUIApplication, into field: XCUIElement, _ first: String, then second: String, file: StaticString = #filePath, line: UInt = #line) {
      requireFocus(app, on: field, "before typing", file: file, line: line)
      field.typeText(first)
      XCTAssertTrue(holds(field, first), "Typed \(first) but the field holds \(text(of: field).suffix(80))", file: file, line: line)
      requireFocus(app, on: field, "after typing \(first)", file: file, line: line)

      XCTAssertTrue(element(app, ChapterAccessibilityID.editorUnsaved).waitForNonExistence(timeout: 10), "The edit was never saved", file: file, line: line)
      XCTAssertTrue(element(app, ChapterAccessibilityID.editorSaved).waitForExistence(timeout: 10), "The edit was not autosaved", file: file, line: line)
      requireFocus(app, on: field, "after the autosave", file: file, line: line)

      field.typeText(second)
      XCTAssertTrue(holds(field, first + second), "Typed \(first)\(second) but the field holds \(text(of: field).suffix(80))", file: file, line: line)
      requireFocus(app, on: field, "after typing \(second)", file: file, line: line)
    }

    @MainActor
    private func requireFocus(_ app: XCUIApplication, on field: XCUIElement, _ moment: String, file: StaticString, line: UInt) {
      let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true AND identifier == %@", field.identifier)).firstMatch
      XCTAssertTrue(focused.waitForExistence(timeout: 2), "The field lost keyboard focus \(moment)", file: file, line: line)
      XCTAssertGreaterThan(app.keyboards.count, 0, "The keyboard went away \(moment)", file: file, line: line)
    }

    @MainActor
    private func holds(_ field: XCUIElement, _ typed: String) -> Bool {
      let held = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", typed), object: field)
      return XCTWaiter().wait(for: [held], timeout: 2) == .completed
    }

    @MainActor
    private func text(of field: XCUIElement) -> String {
      field.value as? String ?? ""
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
      app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func tap(_ app: XCUIApplication, _ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
      XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element) did not appear in \(app.debugDescription)", file: file, line: line)
      element.tap()
    }
  }
#endif
