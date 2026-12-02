import ShadowUITesting
import XCTest

nonisolated final class MemoirMenuFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")
  private static let actionsPrefix = TodayAccessibilityID.questsRowActions("")
  private static let statePrefix = TodayAccessibilityID.questsRowState("")
  /// AppKit's scroll-bar arrows carry no label or identifier, and the sidebar toggle is the split view's own.
  private static let systemControls: [CoverageExemption] = [.label(""), .label("Hide Sidebar"), .label("Show Sidebar")]

  @MainActor
  func testShouldOfferTheMacMenuCommands() throws {
    try Flow(
      id: "memoir.mac.menu-commands", title: "The Mac menu bar offers New Window, the add commands, Go and the sidebar", app: "Memoir", tags: ["menus"], launch: Self.everything,
      devices: [.mac], audit: .skip, coverageExemptions: Self.systemControls,
      steps: [
        Step("Read the menus", expected: "File keeps New Window beside the add commands, Go lists the screens, View has no tabs and Help no help book.", audit: .skip) { context in
          let app = context.app
          let file = Self.titles(of: "File", in: app)
          for title in ["New Window", "New Quest", "Add Expense", "Add Meal", "Add Budget", "Add Goal", "Add Subscription"] {
            XCTAssertTrue(file.contains(title), "File has \(title): \(file)")
          }
          let go = Self.titles(of: "Go", in: app)
          for title in ["Today", "Quests", "Money", "Meals", "History"] { XCTAssertTrue(go.contains(title), "Go has \(title): \(go)") }
          let view = Self.titles(of: "View", in: app)
          XCTAssertTrue(view.contains { $0 == "Show Sidebar" || $0 == "Hide Sidebar" }, "View has the sidebar toggle: \(view)")
          for title in ["Show Tab Bar", "Show All Tabs"] { XCTAssertFalse(view.contains(title), "View has no \(title): \(view)") }
          let help = Self.titles(of: "Help", in: app)
          XCTAssertFalse(help.contains("Memoir Help"), "Help offers no help book: \(help)")
        },
        Step("Add an expense from the menu", expected: "File > Add Expense opens the expense form on Money.", audit: .skip) { context in
          context.app.activate()
          XCTAssertTrue(Self.isEnabled("Add Expense", in: "File", of: context.app), "Add Expense is enabled while a Memoir window is key")
          Self.choose("Add Expense", in: "File", of: context.app)
          try context.requirePresent(MoneyAccessibilityID.expenseFormAmount, because: "Add Expense opens the form")
        },
        Step("Go to Quests by keyboard and add a quest", expected: "Command-3 shows Quests and Shift-Option-Command-N opens the quest builder.", audit: .skip) { context in
          context.app.typeKey("3", modifierFlags: .command)
          try context.requirePresent(QuestsAccessibilityID.listNewQuest, because: "Command-3 shows Quests")
          context.app.typeKey("n", modifierFlags: [.command, .option, .shift])
          try context.requirePresent(QuestsAccessibilityID.builderName, because: "Shift-Option-Command-N opens the builder")
        },
        Step("Command-N opens a window", expected: "Command-N is New Window on every screen.", audit: .skip) { context in
          context.app.typeKey("6", modifierFlags: .command)
          try context.requirePresent(MoneyAccessibilityID.overviewAddExpense, because: "Command-6 shows Money")
          let before = context.app.windows.count
          context.app.typeKey("n", modifierFlags: .command)
          try context.waitUntil("a second window") { context.app.windows.count == before + 1 }
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldUndoAPostponeWithCommandZ() throws {
    try Flow(
      id: "memoir.mac.today-undo-shortcut", title: "Command-Z undoes a postpone while its toast shows", app: "Memoir", tags: ["today", "menus"], launch: Self.everything,
      devices: [.mac],
      audit: .skip, coverageExemptions: Self.systemControls,
      steps: [
        Step("Postpone a quest and press Command-Z", expected: "The quest opens again, as with the toast's Undo.", audit: .skip) { context in
          context.app.activate()
          var row: XCUIElement?
          try context.waitUntil("an open quest on Today") {
            row = context.identifiers(withPrefix: Self.actionsPrefix).first { $0.exists }
            return row != nil
          }
          let key = String(try XCTUnwrap(row).identifier.dropFirst(Self.actionsPrefix.count))
          context.element(Self.actionsPrefix + key).click()
          try context.waitFor(TodayAccessibilityID.actionSheetMenu("postpone")).click()
          try context.waitFor(TodayAccessibilityID.actionSheetPostponeConfirm).click()
          try context.waitFor(TodayAccessibilityID.toastUndo)
          try context.requirePresent(Self.statePrefix + key, because: "the postponed quest shows its closed state")

          context.app.typeKey("z", modifierFlags: .command)
          try context.waitForAbsence(Self.statePrefix + key)
          try context.requirePresent(Self.actionsPrefix + key, because: "the quest is on the board again")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  private static func titles(of menu: String, in app: XCUIApplication) -> [String] {
    let item = app.menuBars.menuBarItems[menu]
    item.click()
    defer { app.typeKey(.escape, modifierFlags: []) }
    _ = item.menus.menuItems.firstMatch.waitForExistence(timeout: 5)
    return item.menus.menuItems.allElementsBoundByIndex.map(\.title)
  }

  @MainActor
  private static func isEnabled(_ title: String, in menu: String, of app: XCUIApplication) -> Bool {
    let item = app.menuBars.menuBarItems[menu]
    item.click()
    defer { app.typeKey(.escape, modifierFlags: []) }
    return item.menus.menuItems[title].waitForExistence(timeout: 5) && item.menus.menuItems[title].isEnabled
  }

  @MainActor
  private static func choose(_ title: String, in menu: String, of app: XCUIApplication) {
    app.menuBars.menuBarItems[menu].click()
    app.menuBars.menuBarItems[menu].menus.menuItems[title].click()
  }
}
