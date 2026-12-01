import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class MemoirTodayActionsFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")
  private static let actionsPrefix = TodayAccessibilityID.questsRowActions("")
  private static let statePrefix = TodayAccessibilityID.questsRowState("")

  @MainActor
  func testShouldUndoASkipFromTheToast() throws {
    try Flow(
      id: "memoir.today.skip-undo", title: "Skip shows an Undo toast that can be tapped", app: "Memoir", tags: ["today"], launch: Self.everything, devices: [.phone],
      steps: [
        Step("Skip the first open quest and tap Undo", expected: "The row closes, an Undo toast appears, and tapping it opens the quest again.", audit: .skip) { context in
          let row = try Self.firstActionsRow(context)
          let key = String(row.identifier.dropFirst(Self.actionsPrefix.count))
          row.tap()
          try context.tap(TodayAccessibilityID.actionSheetMenu("skip"))
          try context.tap(TodayAccessibilityID.actionSheetSkipConfirm)
          try context.waitFor(TodayAccessibilityID.toastUndo)
          try context.requirePresent(Self.statePrefix + key, because: "the skipped quest shows its closed state")

          let undo = context.element(TodayAccessibilityID.toastUndo)
          XCTAssertGreaterThan(undo.frame.width, 0, "the Undo action keeps its width")
          XCTAssertTrue(undo.isHittable, "Undo can be tapped")
          let bar = context.app.navigationBars.firstMatch
          XCTAssertTrue(bar.exists, "Today has a navigation bar")
          XCTAssertGreaterThanOrEqual(undo.frame.minY, bar.frame.maxY, "the toast sits below the navigation bar")
          let tabBar = context.app.tabBars.firstMatch
          if tabBar.exists { XCTAssertLessThanOrEqual(undo.frame.maxY, tabBar.frame.minY, "the toast sits above the tab bar") }

          try context.tap(TodayAccessibilityID.toastUndo)
          try context.waitForAbsence(Self.statePrefix + key)
          try context.requirePresent(Self.actionsPrefix + key, because: "the quest is on the board again")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  private static func firstActionsRow(_ context: FlowContext) throws -> XCUIElement {
    var row: XCUIElement?
    try context.waitUntil("an open quest on Today") {
      row = context.identifiers(withPrefix: actionsPrefix).first { $0.exists }
      return row != nil
    }
    return try XCTUnwrap(row)
  }
}
