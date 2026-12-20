import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueTripFlows: XCTestCase {
  @MainActor
  func testShouldLimitHowFarATripMayStartBack() throws {
    try Flow(
      id: "accrue.trips.start-window", title: "A trip may start at most three days back", app: "Accrue", tags: ["money", "trips"],
      launch: AccrueLaunch.everythingDefault, devices: .calendarDevices, coverageExemptions: .datePickerParts,
      steps: [
        Step("Try a trip starting four days ago", expected: "The first is refused: nothing earlier than three days ago can be chosen.", coverageExemptions: .systemCalendar) {
          context in
          try context.open(.budgets)
          try context.tap(MoneyAccessibilityID.budgetsAdd)
          try context.tapSegment("Trip", of: MoneyAccessibilityID.budgetFormKind)
          try context.enter("Aarhus", into: MoneyAccessibilityID.budgetFormName)
          try context.enter("3000", into: MoneyAccessibilityID.budgetFormLimit)
          try context.openCalendar(MoneyAccessibilityID.budgetFormFrom, showing: "June 2026")
        } assertions: { context in
          try context.expectDayDisabled("June 11")
          try context.expectDayEnabled("June 12")
        },
        Step("Choose a trip starting three days ago", expected: "The second is accepted.") { context in
          try context.chooseDay("June 12")
          try context.closeCalendar()
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
          try context.waitFor(MoneyAccessibilityID.budgetsAdd)
        } assertions: { context in
          try context.expectText("Aarhus")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldRefuseOverlappingTrips() throws {
    try Flow(
      id: "accrue.trips.no-overlap", title: "A trip overlapping another is flagged while typing, naming it", app: "Accrue", tags: ["money", "trips"],
      launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Create a second trip overlapping the first", expected: "The dates say which trip they share a day with, and Save stays off.") { context in
          try context.open(.budgets)
          try context.tap(MoneyAccessibilityID.budgetsAdd)
          try context.tapSegment("Trip", of: MoneyAccessibilityID.budgetFormKind)
          try context.enter("Overlap", into: MoneyAccessibilityID.budgetFormName)
          try context.enter("1000", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetFormDatesIssue, contains: ["Copenhagen weekend"])
          try context.expectDisabled(MoneyAccessibilityID.budgetFormSave)
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCountTripExpensesInTheTrip() throws {
    let trip = ScenarioRecord.id(.budget, "money-history", "trip")
    let euros = Captured()
    try Flow(
      id: "accrue.trips.expenses-and-deletion", title: "Expenses in a trip's currency count in it; deleting the trip releases them", app: "Accrue",
      tags: ["money", "trips"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .menuButtons,
      steps: [
        Step("Add a kroner expense inside the trip", expected: "It counts in the trip.") { context in
          try context.open(.overview)
          euros.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main))
          try context.openExpenseForm()
          try context.enter("100", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("DKK", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.enter("Taxi", into: MoneyAccessibilityID.expenseFormNote)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.budgetChipReasonTrip)
        },
        Step("Save it", expected: "The expense is saved.") { context in
          try context.saveExpenseForm()
        },
        Step("Add a euro expense inside the trip", expected: "It counts in the monthly budget, since the trip counts only kroner.") { context in
          try context.openExpenseForm()
          try context.enter("10", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("EUR", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.enter("Coffee", into: MoneyAccessibilityID.expenseFormNote)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.budgetChipReasonMonthly)
        },
        Step("Save it and read the trip", expected: "The trip counts the kroner one, the monthly budget the euro one.") { context in
          try context.saveExpenseForm()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(trip), contains: ["DKK 622.00", "DKK 2,500.00"])
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), from: euros.text, by: 10)
        },
        Step("Delete the trip", expected: "Its expenses stay, in no budget until kroner have one, and the monthly budget is as it was.") { context in
          try context.open(.budgets)
          try context.press(MoneyAccessibilityID.budgetRow(trip))
          try context.waitFor(MoneyAccessibilityID.budgetFormDelete)
          try context.tap(MoneyAccessibilityID.budgetFormCancel)
          euros.text = try context.labelText(of: MoneyAccessibilityID.budgetRow(ScenarioRecord.main))
          try context.openMenu(of: MoneyAccessibilityID.budgetRow(trip))
          try context.tap(MoneyAccessibilityID.budgetRowDelete(trip))
          try context.tap(MoneyAccessibilityID.budgetsDeleteConfirm)
        } assertions: { context in
          try context.waitForAbsence(MoneyAccessibilityID.budgetRow(trip))
          try context.expectChange(of: MoneyAccessibilityID.budgetRow(ScenarioRecord.main), from: euros.text, by: 0)
        },
        Step("Open a kroner expense", expected: "It says it counts in no budget.") { context in
          try context.open(.expenses)
          try context.press(MoneyAccessibilityID.expenseRow(try context.row(named: "Taxi", prefix: MoneyRowPrefix.expense)))
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.expenseUnbudgeted)
        },
      ]
    ).run(in: self)
  }
}
