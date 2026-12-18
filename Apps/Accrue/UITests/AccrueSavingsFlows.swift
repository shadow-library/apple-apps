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
          try context.expectLabel(MoneyAccessibilityID.savingsStanding, contains: ["€584.00", "€2,084.00"])
          try context.expectLabel(MoneyAccessibilityID.savingsPace, contains: ["€194.67"])
          try context.waitFor(MoneyAccessibilityID.savingsLiveMonth)
          for (month, deposit) in [("2026-05-01", "€169.00"), ("2026-04-01", "€154.00"), ("2026-03-01", "€261.00")] {
            try context.expectLabel(MoneyAccessibilityID.savingsMonth(month), contains: [deposit])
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
  func testShouldDrawOnSavingsOnlyForOneOffs() throws {
    let savings = Captured()
    let home = Captured()
    try Flow(
      id: "accrue.savings.pay-from-savings", title: "Only a one-off expense can draw on savings", app: "Accrue",
      tags: ["money", "savings"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Draw on savings for a small expense", expected: "Refused: only a one-off can draw on savings.") { context in
          try context.open(.overview)
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
          savings.text = try context.labelText(of: MoneyAccessibilityID.overviewSavingsBalance)
          try context.openExpenseForm()
          try context.enter("20", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("EUR", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.choose("Home · EUR", in: MoneyAccessibilityID.budgetChipPicker)
          try context.enter("10", into: MoneyAccessibilityID.expenseFormFromSavings)
          try context.tap(MoneyAccessibilityID.expenseFormSave)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseFormFailure, contains: [FinanceCode.notOneOff])
        },
        Step("Name a goal on the small expense", expected: "A goal's purchase is exempt from the one-off rule.") { context in
          try context.choose("Headphones", in: MoneyAccessibilityID.expenseFormGoal)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.expenseFormSavingsNoteGoal)
          try context.waitForAbsence(MoneyAccessibilityID.expenseFormSavingsNoteOneOff, timeout: 2)
        },
        Step("Draw on savings for a large expense", expected: "The form shows the most that can be drawn and the one-off threshold.") { context in
          try context.choose("No goal", in: MoneyAccessibilityID.expenseFormGoal)
          try context.clearAndEnter("3000", into: MoneyAccessibilityID.expenseFormAmount)
          try context.clearAndEnter("100", into: MoneyAccessibilityID.expenseFormFromSavings)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseFormSavingsNoteOneOff, contains: ["€"])
          try context.expectLabel(MoneyAccessibilityID.expenseFormSavingsNoteAvailable, contains: ["€2,084.00"])
        },
        Step("Save the draw", expected: "The budget counts the expense without the part drawn, and savings fall by it.") { context in
          try context.saveExpenseForm()
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), from: home.text, by: 2_900)
          try context.expectChange(of: MoneyAccessibilityID.overviewSavingsBalance, from: savings.text, by: -100)
        },
      ]
    ).run(in: self)
  }
}
