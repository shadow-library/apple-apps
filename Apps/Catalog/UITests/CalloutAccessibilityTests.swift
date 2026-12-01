import XCTest

nonisolated final class CalloutAccessibilityTests: XCTestCase {
  @MainActor
  func testShouldNotExposeTheCalloutSymbolAsAnElement() throws {
    let app = XCUIApplication()
    app.launchArguments = ["-component", "callout", "-appearance", "light", "-scroll", "0"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Chapter 42 is canon"].waitForExistence(timeout: 10))

    let elements = flatten(try app.snapshot())
    let title = try XCTUnwrap(elements.first { $0.label == "Chapter 42 is canon" })
    let symbols = elements.filter { element in
      element.elementType == .image && element.frame.minX < title.frame.minX && abs(element.frame.midY - title.frame.midY) < title.frame.height * 2
    }
    XCTAssertTrue(symbols.isEmpty, "The callout symbol is exposed: \(symbols.map(\.label))")
    XCTAssertFalse(elements.contains { $0.label == "Selected" }, "A callout reads its symbol as Selected")
  }

  private func flatten(_ snapshot: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
    [snapshot] + snapshot.children.flatMap(flatten)
  }
}
