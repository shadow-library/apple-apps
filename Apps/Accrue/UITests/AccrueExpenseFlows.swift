import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueExpenseFlows: XCTestCase {
  @MainActor
  func testShouldAddEditDeleteAndRestoreAnExpense() throws {
    let expense = Captured()
    let spent = Captured()
    let total = MoneyAccessibilityID.overviewSpentTotal("EUR")
    try Flow(
      id: "accrue.expenses.add-edit-delete-undo", title: "An expense is added, edited, deleted, brought back and deleted for good", app: "Accrue", tags: ["money", "expenses"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Add an expense", expected: "It is listed and the month's total rises by it.") { context in
          try context.open(.overview)
          spent.text = try context.labelText(of: total)
          try context.addExpense(amount: "24.90", note: "Lunch")
        } assertions: { context in
          try context.expectChange(of: total, from: spent.text, by: Decimal(string: "24.90") ?? 0)
          expense.text = try context.expenseRow(named: "Lunch").uuidString
        },
        Step("Edit its amount and note", expected: "The detail shows the new amount and note.") { context in
          try context.press(MoneyAccessibilityID.expenseRow(try expense.id()))
          try context.tap(MoneyAccessibilityID.expenseEdit)
          try context.clearAndEnter("30", into: MoneyAccessibilityID.expenseFormAmount)
          try context.clearAndEnter("Team lunch", into: MoneyAccessibilityID.expenseFormNote)
          try context.saveExpenseForm()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseSummary, contains: ["30.00"])
          try context.expectLabel(MoneyAccessibilityID.expenseNote, contains: ["Team lunch"])
        },
        Step("Delete it, then undo", expected: "The deletion is said, and Undo brings the edited expense back.") { context in
          try context.deleteOpenExpense()
          try context.tap(MoneyAccessibilityID.expenseUndo)
          try context.waitForAbsence(MoneyAccessibilityID.expenseUndo)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseSummary, contains: ["30.00"])
          try context.expectLabel(MoneyAccessibilityID.expenseNote, contains: ["Team lunch"])
        },
        Step("Delete it and go back", expected: "Its row is gone and the month's total is what it was before it.") { context in
          try context.deleteOpenExpense()
          try context.tap(MoneyAccessibilityID.expenseBack)
          try context.waitForAbsence(MoneyAccessibilityID.expenseBack)
        } assertions: { context in
          try context.expectChange(of: total, from: spent.text, by: 0)
          try context.requireAbsent(MoneyAccessibilityID.expenseRow(try expense.id()), because: "the expense was deleted")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldFilterExpenses() throws {
    try Flow(
      id: "accrue.expenses.filters", title: "Filters narrow the list, each leaves by its chip, and Clear Filters drops them all", app: "Accrue", tags: ["money", "expenses"],
      launch: AccrueLaunch.moneyHistory, coverageExemptions: .menuButtons,
      steps: [
        Step("Filter by a category", expected: "Only the Pets expense is counted.") { context in
          try context.open(.expenses)
          try context.applyFilters { try context.flip(MoneyAccessibilityID.expenseFiltersCategory("pets")) }
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expensesChip("category-pets"))
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€32.00"], excludes: ["DKK"])
        },
        Step("Remove the chip", expected: "Every expense is counted again.") { context in
          try context.removeChip("category-pets")
        } assertions: { context in
          try context.waitForAbsence(MoneyAccessibilityID.expensesChip("category-pets"))
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€5,627.50", "DKK 522.00"])
        },
        Step("Filter by refunded", expected: "Only the refunded expense is counted, at what is left of it.") { context in
          try context.applyFilters { try context.flip(MoneyAccessibilityID.expenseFiltersKind("refunded")) }
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expenseRow(ScenarioRecord.id(.expense, "money-history", "home-2026-06-02")))
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€177.50"], excludes: ["DKK"])
        },
        Step("Add a filter nothing meets", expected: "No kroner expense was refunded, so the list says nothing matches.") { context in
          try context.applyFilters { try context.flip(MoneyAccessibilityID.expenseFiltersCurrency("DKK")) }
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expensesClearEmpty)
          try context.requireNoIdentifier(withPrefix: MoneyRowPrefix.expense, because: "nothing matches both filters")
        },
        Step("Clear the filters", expected: "Both chips go and every expense is counted.") { context in
          try context.press(MoneyAccessibilityID.expensesClearEmpty)
        } assertions: { context in
          try context.requireNoIdentifier(withPrefix: MoneyAccessibilityID.expensesChip(""), because: "every filter was cleared")
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€5,627.50", "DKK 522.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSeeTheMonthsExpensesFromOverview() throws {
    try Flow(
      id: "accrue.expenses.see-all", title: "See All on Overview lists its month, and dropping the dates lists everything", app: "Accrue", tags: ["money", "expenses"],
      launch: AccrueLaunch.moneyHistory, coverageExemptions: .menuButtons,
      steps: [
        Step("Open See All", expected: "The list counts June in every currency, as Overview does.") { context in
          try context.open(.overview)
          try context.press(MoneyAccessibilityID.overviewExpensesSeeAll)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expensesChip("dates"))
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€537.50", "DKK 522.00"])
        },
        Step("Remove the dates", expected: "The earlier months are counted too.") { context in
          try context.touchRemoveChip("dates")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€5,627.50"])
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class AccrueQuickAddFlows: XCTestCase {
  @MainActor
  func testShouldAddFromMoreThanOneTab() throws {
    let coffee = ScenarioRecord.id(.preset, "everything-default", "coffee")
    let shawarma = ScenarioRecord.id(.preset, "everything-default", "shawarma")
    let budget = Captured()
    try Flow(
      id: "accrue.quick-add.tabs", title: "The Add Expense button opens the form, lists the presets when held, and leaves on a pushed screen", app: "Accrue",
      tags: ["money", "expenses", "presets"], launch: AccrueLaunch.everythingDefault, devices: [.phone], coverageExemptions: .menuButtons,
      steps: [
        Step("Look at Budgets", expected: "Budgets adds budgets, so it has no Add Expense button.") { context in
          try context.open(.budgets)
          budget.text = try context.labelText(of: MoneyAccessibilityID.budgetRow(ScenarioRecord.main))
        } assertions: { context in
          try context.requireAbsent(NavigationAccessibilityID.quickAddExpense, because: "Budgets has an Add of its own")
        },
        Step("Add an expense from Overview", expected: "The form opens without the button and the tab bar.") { context in
          try context.open(.overview)
          try context.tap(NavigationAccessibilityID.quickAddExpense)
          try context.waitFor(MoneyAccessibilityID.expenseFormAmount)
        } assertions: { context in
          try context.requireAbsent(NavigationAccessibilityID.quickAddExpense, because: "a pushed screen has its own work")
          try context.requireAbsent(NavigationAccessibilityID.tab("budgets"), because: "a pushed screen takes the whole height")
        },
        Step("Save it", expected: "Overview shows again with the button and the tab bar, and the budget counts the expense.") { context in
          try context.enter("20", into: MoneyAccessibilityID.expenseFormAmount)
          try context.saveExpenseForm()
          try context.waitFor(NavigationAccessibilityID.quickAddExpense)
          try context.open(.budgets)
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.budgetRow(ScenarioRecord.main), from: budget.text, by: 20)
        },
        Step("Tap Coffee in Expenses", expected: "It is logged at once and counted in the list, with a toast that offers Undo.") { context in
          try context.open(.expenses)
          try context.tapPreset(coffee)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.presetToastUndo)
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€23.50"])
        },
        Step("Tap Shawarma in Overview and log two", expected: "The sheet asks how many, and Overview counts both at €16.00.") { context in
          try context.open(.overview)
          try context.tapPreset(shawarma)
          try context.clearAndEnter("2", into: MoneyAccessibilityID.presetQuantityField)
          try context.tap(MoneyAccessibilityID.presetQuantityLog)
          try context.waitForAbsence(MoneyAccessibilityID.presetQuantityLog)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSpentTotal("EUR"), contains: ["€39.50"])
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  fileprivate func deleteOpenExpense(file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(MoneyAccessibilityID.expenseDelete, file: file, line: line)
    try tap(MoneyAccessibilityID.expenseDeleteConfirm, file: file, line: line)
    try waitFor(MoneyAccessibilityID.expenseDeleted, file: file, line: line)
  }

  fileprivate func applyFilters(file: StaticString = #filePath, line: UInt = #line, _ choose: () throws -> Void) throws {
    try press(MoneyAccessibilityID.expensesFilters, file: file, line: line)
    try waitFor(MoneyAccessibilityID.expenseFiltersApply, file: file, line: line)
    try choose()
    try tap(MoneyAccessibilityID.expenseFiltersApply, file: file, line: line)
    try waitForAbsence(MoneyAccessibilityID.expenseFiltersApply, file: file, line: line)
  }
}

extension FlowContext {
  /// Only a chip's cross removes it, under the id its tag derives from the chip's own.
  fileprivate func removeChip(_ chip: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try press("\(MoneyAccessibilityID.expensesChip(chip)).remove", file: file, line: line)
  }

  /// On a screen without the tab bar iOS keeps a stale navigation bar height after the audit's text sizes, so XCTest calls the chip covered though a touch reaches it.
  fileprivate func touchRemoveChip(_ chip: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let identifier = "\(MoneyAccessibilityID.expensesChip(chip)).remove"
    try waitFor(identifier, file: file, line: line)
    element(identifier).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
  }
}
