import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueRefundFlows: XCTestCase {
  @MainActor
  func testShouldRefundPartAndRestOfAnExpense() throws {
    let expense = Captured()
    let spent = Captured()
    try Flow(
      id: "accrue.refunds.part-and-rest", title: "Refund part of an expense, then the rest", app: "Accrue", tags: ["money", "refunds"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .datePickerParts,
      steps: [
        Step("Add an expense", expected: "The expense is on the list and the month's total rises by it.") { context in
          try context.open(.overview)
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewSpentTotal("EUR"))
          try context.addExpense(amount: "100", note: "Shoes")
        } assertions: { context in
          expense.text = try context.expenseRow(named: "Shoes").uuidString
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: 100)
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewSpentTotal("EUR"))
        },
        Step("Refund more than the amount", expected: "Refused inline.") { context in
          try context.press(MoneyAccessibilityID.expenseRow(try expense.id()))
          try context.tap(MoneyAccessibilityID.expenseRefund)
          try context.tapSegment("Partial refund", of: MoneyAccessibilityID.refundMode)
          try context.enter("200", into: MoneyAccessibilityID.refundAmount)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.refundAmountIssue)
          try context.expectDisabled(MoneyAccessibilityID.refundSave)
        },
        Step("Refund zero", expected: "Refused inline.") { context in
          try context.clearAndEnter("0", into: MoneyAccessibilityID.refundAmount)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.refundAmountIssue)
          try context.expectDisabled(MoneyAccessibilityID.refundSave)
        },
        Step("Refund part from the detail", expected: "One history line says refunded and the amount falls.") { context in
          try context.clearAndEnter("30", into: MoneyAccessibilityID.refundAmount)
          try context.waitForAbsence(MoneyAccessibilityID.refundAmountIssue)
          try context.tap(MoneyAccessibilityID.refundSave)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseRefundedBadgePartial, contains: ["€30.00"])
          try context.expectLabel(MoneyAccessibilityID.expenseRefundNote, contains: ["€100.00", "€70.00"])
          try context.expectRefundLines(1)
        },
        Step("Read the month's total", expected: "The month's total falls with the amount.") { context in
          try context.goBack()
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: -30)
        },
        Step("Refund the rest from the row's menu", expected: "After the full refund the expense shows Refunded and offers no refund.") { context in
          let row = try expense.id()
          try context.openMenu(of: MoneyAccessibilityID.expenseRow(row))
          try context.tap(MoneyAccessibilityID.expenseRowRefund(row))
          try context.tap(MoneyAccessibilityID.refundSave)
          try context.waitForAbsence(MoneyAccessibilityID.refundSave)
          try context.press(MoneyAccessibilityID.expenseRow(row))
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expenseRefundedBadgeFull)
          try context.waitForAbsence(MoneyAccessibilityID.expenseRefund, timeout: 5)
          try context.expectRefundLines(2)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldBringBackARefundedExpense() throws {
    let expense = Captured()
    let spent = Captured()
    try Flow(
      id: "accrue.refunds.undo-delete", title: "Undoing the deletion of a refunded expense brings its refund and history back", app: "Accrue", tags: ["money", "refunds"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .datePickerParts,
      steps: [
        Step("Add an expense and refund part of it", expected: "It shows its refund.") { context in
          try context.open(.overview)
          try context.addExpense(amount: "100", note: "Shoes")
          expense.text = try context.expenseRow(named: "Shoes").uuidString
          try context.press(MoneyAccessibilityID.expenseRow(try expense.id()))
          try context.tap(MoneyAccessibilityID.expenseRefund)
          try context.tapSegment("Partial refund", of: MoneyAccessibilityID.refundMode)
          try context.enter("30", into: MoneyAccessibilityID.refundAmount)
          try context.tap(MoneyAccessibilityID.refundSave)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseRefundedBadgePartial, contains: ["€30.00"])
          try context.expectRefundLines(1)
        },
        Step("Read the month's total, then delete the expense", expected: "The page offers to undo it.") { context in
          try context.goBack()
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewSpentTotal("EUR"))
          try context.press(MoneyAccessibilityID.expenseRow(try expense.id()))
          try context.tap(MoneyAccessibilityID.expenseDelete)
          try context.tap(MoneyAccessibilityID.expenseDeleteConfirm)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expenseUndo)
        },
        Step("Undo", expected: "The expense is back with its refund and its refund line, and the total is what it was.") { context in
          try context.tap(MoneyAccessibilityID.expenseUndo)
          try context.waitForAbsence(MoneyAccessibilityID.expenseUndo)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseRefundedBadgePartial, contains: ["€30.00"])
          try context.expectLabel(MoneyAccessibilityID.expenseRefundNote, contains: ["€100.00", "€70.00"])
          try context.expectRefundLines(1)
          try context.goBack()
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldReturnARefundedDrawToSavings() throws {
    let purchase = ScenarioRecord.id(.expense, "goal-ready", "bike-shop")
    let savings = Captured()
    try Flow(
      id: "accrue.savings.refund-returns", title: "Refunding an expense that drew on savings returns the draw", app: "Accrue",
      tags: ["money", "savings"], launch: AccrueLaunch.goalReady, coverageExemptions: .datePickerParts,
      steps: [
        Step("Refund the expense that drew on savings", expected: "The part that no longer fits is said to return to savings.") { context in
          try context.open(.overview)
          savings.text = try context.labelText(of: MoneyAccessibilityID.overviewSavingsBalance("EUR"))
          try context.press(MoneyAccessibilityID.expenseRow(purchase))
          try context.tap(MoneyAccessibilityID.expenseRefund)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.refundReturnedNote, contains: ["€480.00"])
        },
        Step("Save the refund", expected: "Savings rise by the returned part in the same write.") { context in
          try context.tap(MoneyAccessibilityID.refundSave)
          try context.waitFor(MoneyAccessibilityID.expenseRefundedBadgeFull)
          try context.goBack()
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewSavingsBalance("EUR"), from: savings.text, by: 480)
        },
      ]
    ).run(in: self)
  }
}
