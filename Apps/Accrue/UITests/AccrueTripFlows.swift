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
    let home = Captured()
    try Flow(
      id: "accrue.trips.expenses-and-deletion", title: "Expenses in a trip's currency count in it; deleting the trip releases them", app: "Accrue",
      tags: ["money", "trips"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .menuButtons,
      steps: [
        Step("Add a kroner expense inside the trip", expected: "The chip prefills the trip.") { context in
          try context.open(.overview)
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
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
        Step("Add a euro expense inside the trip", expected: "The chip prefills Home, since the trip counts only kroner.") { context in
          try context.openExpenseForm()
          try context.enter("10", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("EUR", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.enter("Coffee", into: MoneyAccessibilityID.expenseFormNote)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.budgetChipReasonHome)
        },
        Step("Save it and read the trip", expected: "The trip counts the kroner one; Home counts the euro one.") { context in
          try context.saveExpenseForm()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(trip), contains: ["DKK 622.00", "DKK 2,500.00"])
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), from: home.text, by: 10)
        },
        Step("Override the euro one's chip to the trip", expected: "The override is kept when the expense is reopened, and the trip counts it at the day's kroner rate.") {
          context in
          try context.press(MoneyAccessibilityID.expenseRow(try context.expenseRow(named: "Coffee")))
          try context.expectLabel(MoneyAccessibilityID.expenseNote, contains: ["Coffee"])
          try context.tap(MoneyAccessibilityID.expenseEdit)
          try context.reveal(MoneyAccessibilityID.budgetChipReasonHome)
          try context.choose("Copenhagen weekend · DKK", in: MoneyAccessibilityID.budgetChipPicker)
          try context.tap(MoneyAccessibilityID.expenseFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.expenseFormSave)
          try context.tap(MoneyAccessibilityID.expenseEdit)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.budgetChipReasonChosen)
        },
        Step("Delete the trip", expected: "Its expenses count in Home again, the kroner ones each at its day's rate.") { context in
          try context.tap(MoneyAccessibilityID.expenseFormCancel)
          try context.open(.budgets)
          try context.expectLabel(MoneyAccessibilityID.budgetRow(trip), contains: ["DKK 696.57"])
          try context.press(MoneyAccessibilityID.budgetRow(trip))
          try context.waitFor(MoneyAccessibilityID.budgetFormDelete)
          try context.waitFor(MoneyAccessibilityID.budgetFormName)
          try context.tap(MoneyAccessibilityID.budgetFormCancel)
          home.text = try context.labelText(of: MoneyAccessibilityID.budgetRow(ScenarioRecord.home))
          try context.openMenu(of: MoneyAccessibilityID.budgetRow(trip))
          try context.tap(MoneyAccessibilityID.budgetRowDelete(trip))
          try context.tap(MoneyAccessibilityID.budgetsDeleteConfirm)
        } assertions: { context in
          try context.waitForAbsence(MoneyAccessibilityID.budgetRow(trip))
          try context.expectChange(of: MoneyAccessibilityID.budgetRow(ScenarioRecord.home), from: home.text, by: Decimal(string: "93.41") ?? 0)
        },
        Step("Open Home", expected: "Home, unlike the trip, cannot be deleted or renamed.") { context in
          try context.press(MoneyAccessibilityID.budgetRow(ScenarioRecord.home))
          try context.waitFor(MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormDelete, timeout: 2)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormName, timeout: 2)
        },
      ]
    ).run(in: self)
  }
}
