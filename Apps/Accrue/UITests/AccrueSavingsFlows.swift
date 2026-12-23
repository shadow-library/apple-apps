import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueSavingsFlows: XCTestCase {
  @MainActor
  func testShouldShowSavedUnderBudget() throws {
    try Flow(
      id: "accrue.savings.standing", title: "Savings shows what can be drawn, the pace and the deposits", app: "Accrue",
      tags: ["money", "savings"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Open Savings", expected: "It shows what can be drawn, the pace, this month and the last months' deposits.") { context in
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.savingsStanding("EUR"), contains: ["€584.00", "€2,084.00"])
          try context.expectLabel(MoneyAccessibilityID.savingsPace("EUR"), contains: ["€194.67"])
          try context.waitFor(MoneyAccessibilityID.savingsLiveMonth("EUR"))
          for (month, deposit) in [("2026-05-01", "€169.00"), ("2026-04-01", "€154.00"), ("2026-03-01", "€261.00")] {
            try context.expectLabel(MoneyAccessibilityID.savingsMonth("EUR", month), contains: [deposit])
          }
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSetACategoryEssential() throws {
    try Flow(
      id: "accrue.savings.essential-category", title: "A category's Essential toggle and its default", app: "Accrue", tags: ["money", "savings"],
      launch: AccrueLaunch.moneyHistory, coverageExemptions: .menuButtons,
      steps: [
        Step("Open Pets' menu", expected: "Pets is essential by the owner's choice.") { context in
          try context.open(.categories)
          try context.press(MoneyAccessibilityID.categoryRowMenu("pets"))
        } assertions: { context in
          try context.expectEssential("pets", true)
          try context.waitFor(MoneyAccessibilityID.categoryRowDefault("pets"))
        },
        Step("Use the Default", expected: "Clearing the choice returns the built-in default.") { context in
          try context.tap(MoneyAccessibilityID.categoryRowDefault("pets"))
          try context.waitForAbsence(MoneyAccessibilityID.categoryRowDefault("pets"))
          try context.press(MoneyAccessibilityID.categoryRowMenu("pets"))
        } assertions: { context in
          try context.expectEssential("pets", false)
          try context.waitForAbsence(MoneyAccessibilityID.categoryRowDefault("pets"), timeout: 2)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldPayForAGoalFromSavings() throws {
    let lisbon = ScenarioRecord.id(.goal, "money-history", "lisbon")
    let savings = Captured()
    let budget = Captured()
    try Flow(
      id: "accrue.savings.pay-from-savings", title: "A goal's purchase is paid for from savings", app: "Accrue",
      tags: ["money", "savings", "goals"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Add an everyday expense", expected: "The form asks nothing about savings.") { context in
          try context.open(.overview)
          budget.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main))
          savings.text = try context.labelText(of: MoneyAccessibilityID.overviewSavingsBalance("EUR"))
          try context.openExpenseForm()
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.expenseFormMerchant)
          try context.requireAbsent(MoneyAccessibilityID.expenseFormFromSavings, because: "only a goal's purchase draws on savings")
        },
        Step("Log a goal's purchase from its page", expected: "The form opens with the goal, its price and what savings hold for it.") { context in
          try context.tap(MoneyAccessibilityID.expenseFormCancel)
          try context.open(.savings)
          try context.press(MoneyAccessibilityID.goalRow(lisbon))
          try context.press(MoneyAccessibilityID.goalLogPurchase)
          try context.waitFor(MoneyAccessibilityID.expenseFormAmount)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.expenseFormFromSavings)
          try context.expectLabel(MoneyAccessibilityID.expenseFormSavingsNoteAvailable, contains: ["€2,084.00"])
          try context.waitFor(MoneyAccessibilityID.expenseFormSavingsNoteGoal)
        },
        Step("Save the purchase", expected: "The budget counts only what savings did not pay, and savings fall by the rest.") { context in
          try context.saveExpenseForm()
          try context.open(.overview)
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), from: budget.text, by: 216)
          try context.expectChange(of: MoneyAccessibilityID.overviewSavingsBalance("EUR"), from: savings.text, by: -584)
        },
      ]
    ).run(in: self)
  }
}
