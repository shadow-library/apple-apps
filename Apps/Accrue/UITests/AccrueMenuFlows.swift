import ShadowUITesting
import XCTest

nonisolated final class AccrueMenuFlows: XCTestCase {
  @MainActor
  func testShouldOfferTheMacMenuCommands() throws {
    try Flow(
      id: "accrue.mac.menu-commands", title: "The Mac menu bar offers New Window, the add commands, Go and the sidebar", app: "Accrue", tags: ["menus"],
      launch: AccrueLaunch.everythingDefault, devices: [.mac], audit: .skip,
      steps: [
        Step("Read the menus", expected: "File keeps New Window beside the add commands, Go lists the screens, View has no tabs and Help no help book.", audit: .skip) { context in
          let app = context.app
          let file = Self.titles(of: "File", in: app)
          for title in ["New Window", "Add Expense", "Add Budget", "Add Subscription", "Add Goal"] { XCTAssertTrue(file.contains(title), "File has \(title): \(file)") }
          let go = Self.titles(of: "Go", in: app)
          for title in ["Overview", "Expenses", "Budgets", "Subscriptions", "Savings", "Categories", "Presets", "Ask"] {
            XCTAssertTrue(go.contains(title), "Go has \(title): \(go)")
          }
          let view = Self.titles(of: "View", in: app)
          XCTAssertTrue(view.contains { $0 == "Show Sidebar" || $0 == "Hide Sidebar" }, "View has the sidebar toggle: \(view)")
          for title in ["Show Tab Bar", "Show All Tabs"] { XCTAssertFalse(view.contains(title), "View has no \(title): \(view)") }
          let help = Self.titles(of: "Help", in: app)
          XCTAssertFalse(help.contains("Shadow Accrue Help"), "Help offers no help book: \(help)")
        },
        Step("Add an expense from the menu", expected: "File > Add Expense opens the expense form.", audit: .skip, coverageExemptions: Self.dateFields) { context in
          context.app.activate()
          XCTAssertTrue(Self.isEnabled("Add Expense", in: "File", of: context.app), "Add Expense is enabled while an app window is key")
          Self.choose("Add Expense", in: "File", of: context.app)
          try context.requirePresent(MoneyAccessibilityID.expenseFormAmount, because: "Add Expense opens the form")
        },
        Step("Add the others by keyboard", expected: "Option-Command-B, U and G each open their form.", audit: .skip, coverageExemptions: Self.dateFields) { context in
          for (key, field) in [
            ("b", MoneyAccessibilityID.budgetFormLimit), ("u", MoneyAccessibilityID.subscriptionFormName), ("g", MoneyAccessibilityID.goalFormName),
          ] {
            context.app.typeKey(key, modifierFlags: [.command, .option])
            try context.requirePresent(field, because: "Option-Command-\(key.uppercased()) opens its form")
          }
        },
        Step("Walk Go by keyboard", expected: "Command-1 to Command-5 show the five sections in order.", audit: .skip) { context in
          for (index, screen) in [AccrueScreen.overview, .expenses, .budgets, .subscriptions, .savings].enumerated() {
            context.app.typeKey("\(index + 1)", modifierFlags: .command)
            try context.requirePresent(screen.anchor, because: "Command-\(index + 1) shows \(screen.rawValue)")
          }
        },
        Step("Press Command-N", expected: "Command-N opens a second window.", audit: .skip) { context in
          let before = context.app.windows.count
          context.app.typeKey("n", modifierFlags: .command)
          try context.waitUntil("a second window") { context.app.windows.count == before + 1 }
        },
      ]
    ).run(in: self)
  }

  private static let dateFields: [CoverageExemption] = .datePickerParts + [.macDatePickerStepper]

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
