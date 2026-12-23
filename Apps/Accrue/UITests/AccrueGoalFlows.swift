import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueGoalFlows: XCTestCase {
  @MainActor
  func testShouldLimitGoalsAndReorderThem() throws {
    let lisbon = ScenarioRecord.id(.goal, "money-history", "lisbon")
    let headphones = ScenarioRecord.id(.goal, "money-history", "headphones")
    try Flow(
      id: "accrue.goals.limit-and-order", title: "At most three active goals, reordered from a row's menu", app: "Accrue",
      tags: ["money", "goals"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Create a third goal", expected: "The third goal is accepted.") { context in
          try context.open(.savings)
          try context.expectEnabled(MoneyAccessibilityID.goalsAdd)
          try context.addGoal(named: "Camera", target: "900")
        } assertions: { context in
          _ = try context.row(named: "Camera", prefix: MoneyRowPrefix.goal)
        },
        Step("Try a fourth", expected: "The fourth is refused: at most three are active.") { context in
          try context.waitFor(MoneyAccessibilityID.goalsAdd)
        } assertions: { context in
          try context.expectDisabled(MoneyAccessibilityID.goalsAdd)
        },
        Step("Move a goal later from its menu", expected: "The goals list in fill order, and the move changes it.") { context in
          try context.expectAbove(MoneyAccessibilityID.goalRow(lisbon), MoneyAccessibilityID.goalRow(headphones))
          try context.openMenu(of: MoneyAccessibilityID.goalRow(lisbon))
          try context.tap(MoneyAccessibilityID.goalRowFillLater(lisbon))
        } assertions: { context in
          try context.expectAbove(MoneyAccessibilityID.goalRow(headphones), MoneyAccessibilityID.goalRow(lisbon))
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldForecastAGoalGently() throws {
    let lisbon = ScenarioRecord.id(.goal, "money-history", "lisbon")
    try Flow(
      id: "accrue.goals.forecast", title: "A goal with a pace shows its forecast and progress", app: "Accrue", tags: ["money", "goals"],
      launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Open a goal with a pace", expected: "The forecast says when, or what would help; the ring reads the goal's progress.") { context in
          try context.open(.savings)
          try context.press(MoneyAccessibilityID.goalRow(lisbon))
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.goalForecast, contains: ["August 2026"])
          try context.expectLabel(MoneyAccessibilityID.goalProgress, contains: ["73%", "€800.00"])
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldKeepAGoalDateOutOfThePast() throws {
    let headphones = ScenarioRecord.id(.goal, "money-history", "headphones")
    try Flow(
      id: "accrue.goals.date-in-future", title: "A goal's target date cannot be in the past", app: "Accrue", tags: ["money", "goals"],
      launch: AccrueLaunch.moneyHistory, devices: .calendarDevices, coverageExemptions: .datePickerParts,
      steps: [
        Step("Set a target date in the past", expected: "A date before today cannot be chosen; today and later can.", coverageExemptions: .systemCalendar) {
          context in
          try context.open(.savings)
          try context.press(MoneyAccessibilityID.goalRow(headphones))
          try context.tap(MoneyAccessibilityID.goalEdit)
          try context.flip(MoneyAccessibilityID.goalFormHasDate)
          try context.openCalendar(MoneyAccessibilityID.goalFormDate, showing: "June 2026")
        } assertions: { context in
          try context.expectDayDisabled("June 14")
          try context.expectDayEnabled("June 16")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldNotBuyAGoalWithoutAnExpense() throws {
    let headphones = ScenarioRecord.id(.goal, "money-history", "headphones")
    try Flow(
      id: "accrue.goals.bought-needs-expense", title: "A goal no expense names cannot be marked bought", app: "Accrue", tags: ["money", "goals"],
      launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Mark a goal bought with no expense naming it", expected: "Refused: no expense buys it yet.") { context in
          try context.open(.savings)
          try context.press(MoneyAccessibilityID.goalRow(headphones))
          try context.press(MoneyAccessibilityID.goalMarkBought)
          try context.tap(MoneyAccessibilityID.goalConfirm)
        } assertions: { context in
          try context.expectErrorCode(MoneyAccessibilityID.goalFailure, FinanceCode.goalNotPurchased)
          try context.waitFor(MoneyAccessibilityID.goalMarkBought)
        }
      ]
    ).run(in: self)
  }

  /// Xcode's accessibility audit crashes testmanagerd on this scenario's Savings screen, every run; other flows audit Savings.
  private static let savingsAudit = StepAudit.skip

  @MainActor
  func testShouldBuyAGoalAfterCoolingOff() throws {
    let bike = ScenarioRecord.id(.goal, "goal-ready", "bike")
    let savings = Captured()
    let kayak = Captured()
    try Flow(
      id: "accrue.goals.bought", title: "A goal named on an expense after the cooling-off is marked bought", app: "Accrue",
      tags: ["money", "goals"], launch: AccrueLaunch.goalReady, coverageExemptions: .datePickerParts,
      steps: [
        Step("Read savings", expected: "Savings show what the closed months left, less what the bike's purchase drew.", audit: Self.savingsAudit) { context in
          try context.open(.savings)
        } assertions: { context in
          savings.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding("EUR"))
        },
        Step("Add a second goal after the bike", expected: "It fills from what the bike leaves of savings.") { context in
          try context.open(.savings)
          try context.addGoal(named: "Kayak", target: "1000")
          kayak.text = try context.row(named: "Kayak", prefix: MoneyRowPrefix.goal).uuidString
          try context.press(MoneyAccessibilityID.goalRow(try kayak.id()))
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.goalProgress, contains: ["€84.00"])
        },
        Step("Mark the bike bought from its screen", expected: "The goal is bought and can’t be marked again.") { context in
          try context.goBack()
          try context.press(MoneyAccessibilityID.goalRow(bike))
          try context.press(MoneyAccessibilityID.goalMarkBought)
          try context.tap(MoneyAccessibilityID.goalConfirm)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.goalNoticeBought)
          try context.waitForAbsence(MoneyAccessibilityID.goalMarkBought, timeout: 5)
        },
        Step("Open the second goal", expected: "The bike is listed as bought, and what its fill held beyond its draw goes to the next goal.") { context in
          try context.goBack()
          try context.reveal(MoneyAccessibilityID.goalSettledRow(bike))
          try context.press(MoneyAccessibilityID.goalRow(try kayak.id()))
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.goalProgress, contains: ["€104.00"])
        },
        Step("Read savings again", expected: "Marking a goal bought moves no money: savings are what they were.", audit: Self.savingsAudit) { context in
          try context.open(.savings)
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding("EUR"), from: savings.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldWaitOutTheCoolingOff() throws {
    try Flow(
      id: "accrue.goals.cooling-off", title: "A goal created today cannot be bought before its cooling-off ends", app: "Accrue",
      tags: ["money", "goals"], launch: AccrueLaunch.moneyHistory, devices: .calendarDevices, coverageExemptions: .datePickerParts,
      steps: [
        Step("Create a goal today", expected: "The goal is saved.") { context in
          try context.open(.savings)
          try context.addGoal(named: "Camera", target: "50")
        } assertions: { context in
          _ = try context.row(named: "Camera", prefix: MoneyRowPrefix.goal)
        },
        Step("Try to date its purchase ahead", expected: "A purchase cannot be dated after today.", coverageExemptions: .systemCalendar) { context in
          try context.open(.overview)
          try context.openExpenseForm()
          try context.enter("50", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("EUR", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.openCalendar(MoneyAccessibilityID.expenseFormDate, showing: "June 2026")
        } assertions: { context in
          try context.expectDayEnabled("June 15")
          try context.expectDayDisabled("June 16")
        },
        Step("Buy the goal today", expected: "Refused with the date it can be bought from, three days after it was made.") { context in
          try context.closeCalendar()
          try context.choose("Camera", in: MoneyAccessibilityID.expenseFormGoal)
          try context.tap(MoneyAccessibilityID.expenseFormSave)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expenseFormFailure, contains: [FinanceCode.coolingOffNotMet, "Jun 18, 2026"])
        },
      ]
    ).run(in: self)
  }
}
