import ShadowUITesting
import XCTest

nonisolated final class MemoirHistoryFlows: XCTestCase {
  private static func expect(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
    guard condition else { throw FlowExpectationFailure(message, file: file, line: line) }
  }

  @MainActor
  func testShouldListHistoryRowsDownTheScreen() throws {
    try Flow(
      id: "memoir.history.stream", title: "History lists its rows down the screen", app: "Memoir", tags: ["history"], launch: UITestLaunch(scenario: "money-history"),
      steps: [
        Step("Open History", expected: "The filters, the first record rows and the totals are on screen, inside the window.") { context in
          try context.openReflect("history")
          try context.waitFor(ReflectAccessibilityID.historyFilterAll)
          try context.waitFor(ReflectAccessibilityID.historyTotals)
          try context.waitUntil("a history row") { context.hasIdentifier(withPrefix: ReflectAccessibilityID.historyRow("")) }
        } assertions: { context in
          let window = context.app.windows.firstMatch.frame
          let rows = context.identifiers(withPrefix: ReflectAccessibilityID.historyRow("")).filter(\.exists)
          let first = try XCTUnwrap(rows.first)
          try Self.expect(first.frame.minX >= window.minX, "the first row starts inside the window (minX \(first.frame.minX))")
          try Self.expect(first.frame.maxX <= window.maxX, "the first row ends inside the window (maxX \(first.frame.maxX))")
          try Self.expect(first.frame.width >= 280, "the rows keep a readable width beside any sidebar (width \(first.frame.width))")
          let second = try XCTUnwrap(rows.dropFirst().first)
          try Self.expect(abs(second.frame.minX - first.frame.minX) < 1 && second.frame.minY > first.frame.minY, "the rows stack in one column")
          try Self.expect(context.element(ReflectAccessibilityID.historyFilterAll).frame.minX >= window.minX, "the filters start inside the window")
          if context.device.kind == .mac {
            let today = context.element(NavigationAccessibilityID.sidebarRow("today"))
            try Self.expect(today.exists && today.isHittable, "the sidebar stays on screen and its Today row can be reached")
          }
        }
      ]
    ).run(in: self)
  }
}
