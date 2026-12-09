import Foundation
import ShadowCore
import ShadowUITesting
import XCTest

nonisolated class MemoirMoneyFlowCase: XCTestCase {
  fileprivate static let everythingDefault = UITestLaunch(scenario: "everything-default")
  fileprivate static let moneyHistory = UITestLaunch(scenario: "money-history")
  fileprivate static let goalReady = UITestLaunch(scenario: "goal-ready")
  fileprivate static let datePickerParts: [CoverageExemption] = [.descendants(of: .datePicker)]
  /// SwiftUI's Menu nests a bare, unlabelled button inside the identified one, and the exemption can't name it.
  fileprivate static let menuButtons: [CoverageExemption] = datePickerParts + [.nested(.button, in: .button)]
  fileprivate static let systemCalendar: [CoverageExemption] = [.role(.datePicker)]
  /// The system calendar's month and day controls and its dismiss region exist only on the phone.
  fileprivate static let calendarDevices: Set<UITestDevice.Kind> = [.phone]
}

nonisolated final class MemoirBudgetFlows: MemoirMoneyFlowCase {
  @MainActor
  func testShouldStageLimitChanges() throws {
    try Flow(
      id: "memoir.budgets.limit-staging", title: "Raising Home's limit waits for next month, lowering applies at once", app: "Memoir",
      checklist: ["13.1"], tags: ["money", "budgets"], launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Raise Home's limit", expected: "The form says the raise applies next month; this month's limit is unchanged.") { context in
          try context.openHomeBudget()
          try context.clearAndEnter("1800", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetFormLimitNoteStaged, contains: ["€1,500.00"])
        },
        Step("Save the raise", expected: "Home keeps this month's limit and shows the raise from next month.") { context in
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitFor(MoneyAccessibilityID.budgetsAdd)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.home), contains: ["€1,500.00", "€1,800.00"])
        },
        Step("Lower the limit", expected: "Lowering applies at once and the pending raise is dropped.") { context in
          try context.openHomeBudget()
          try context.clearAndEnter("1400", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetFormLimitNoteAppliedDropping, contains: ["€1,800.00"])
        },
        Step("Save the lowering", expected: "Home shows the lower limit and no pending raise.") { context in
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitFor(MoneyAccessibilityID.budgetsAdd)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.home), contains: ["€1,400.00"], excludes: ["€1,800.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldRefuseSecondLimitChangeInAMonth() throws {
    try Flow(
      id: "memoir.budgets.limit-refused", title: "A second limit change in a month is refused", app: "Memoir", checklist: ["13.2"], tags: ["money", "budgets"],
      launch: Self.everythingDefault, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Raise Home's limit again", expected: "The change is refused: this month's limit has already changed, raise it again next month.") { context in
          try context.openHomeBudget()
          try context.clearAndEnter("1800", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.budgetFormLimitNoteRefused)
          try context.expectDisabled(MoneyAccessibilityID.budgetFormSave)
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAllowOneMonthlyBudgetPerCurrency() throws {
    try Flow(
      id: "memoir.budgets.one-monthly-per-currency", title: "A second monthly budget in one currency is not offered", app: "Memoir", checklist: ["13.3"],
      tags: ["money", "budgets"], launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Add a monthly budget in kroner", expected: "The monthly budget is saved.") { context in
          try context.openBudgets()
          try context.tap(MoneyAccessibilityID.budgetsAdd)
          try context.tapSegment("Monthly", of: MoneyAccessibilityID.budgetFormKind)
          try context.waitFor(MoneyAccessibilityID.budgetFormCurrency)
          try context.enter("Kroner spending", into: MoneyAccessibilityID.budgetFormName)
          try context.enter("4000", into: MoneyAccessibilityID.budgetFormLimit)
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitFor(MoneyAccessibilityID.budgetsAdd)
        } assertions: { context in
          try context.expectText("Kroner spending")
        },
        Step("Try a second one in kroner", expected: "There is no currency left for a second monthly budget, and nothing can be saved.") { context in
          try context.tap(MoneyAccessibilityID.budgetsAdd)
          try context.tapSegment("Monthly", of: MoneyAccessibilityID.budgetFormKind)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.budgetFormTurnOnCurrency)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormCurrency, timeout: 5)
          try context.expectDisabled(MoneyAccessibilityID.budgetFormSave)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldMoveBudgetPaceWithSpending() throws {
    try Flow(
      id: "memoir.budgets.pace", title: "A budget's pace moves from on track to at risk to over", app: "Memoir", checklist: ["13.9"], tags: ["money", "budgets"],
      launch: Self.everythingDefault, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Spend part of Home's limit", expected: "Home is on track, with what is safe to spend a day.") { context in
          try context.addExpense(amount: "600", note: "Furniture")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), contains: ["On track", "a day to stay within"])
        },
        Step("Spend to 80 percent", expected: "Home is at risk.") { context in
          try context.addExpense(amount: "600", note: "Laptop")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), contains: ["At risk"])
        },
        Step("Spend past the limit", expected: "Home is over.") { context in
          try context.addExpense(amount: "400", note: "Bike")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), contains: ["Over by €100.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAddBudgetsUpApproximately() throws {
    let consolidated = Captured()
    try Flow(
      id: "memoir.budgets.consolidated", title: "The consolidated view adds budgets in euros, approximately, leaving pending rates out", app: "Memoir",
      checklist: ["13.10"], tags: ["money", "budgets"], launch: Self.everythingDefault, devices: Self.calendarDevices, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Turn on the consolidated view", expected: "It adds the budgets in euros, labelled approximate.") { context in
          try context.openMoney()
          try context.toggleRevealed(MoneyAccessibilityID.overviewConsolidatedToggle)
        } assertions: { context in
          consolidated.text = try context.labelText(of: MoneyAccessibilityID.overviewConsolidatedApproximate)
        },
        Step("Add a kroner expense whose day has a rate", expected: "The consolidated spending rises by its euro value; the total in euros leaves nothing out.") { context in
          try context.addExpense(amount: "100", note: "Ferry", currency: "DKK")
          try context.toggleRevealed(MoneyAccessibilityID.overviewSpentHomeToggle)
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewConsolidatedApproximate, from: consolidated.text, by: Decimal(string: "13.41") ?? 0)
          try context.waitForAbsence(MoneyAccessibilityID.overviewPendingNote, timeout: 2)
          consolidated.text = try context.labelText(of: MoneyAccessibilityID.overviewConsolidatedApproximate)
        },
        Step(
          "Add a kroner expense dated a day without a rate", expected: "Its rate is pending, so it doesn't count against what is left.",
          coverageExemptions: Self.systemCalendar
        ) { context in
          try context.addExpense(amount: "100", note: "Museum", currency: "DKK", day: "June 14")
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.overviewPendingNote)
          try context.expectChange(of: MoneyAccessibilityID.overviewConsolidatedApproximate, from: consolidated.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldShowSavedUnderBudget() throws {
    try Flow(
      id: "memoir.savings.card", title: "Saved under budget shows what can be drawn, the pace and the deposits", app: "Memoir", checklist: ["14.1"],
      tags: ["money", "savings"], launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Open the savings card", expected: "It shows what can be drawn, the pace, this month and the last months' deposits.") { context in
          try context.openMoney()
          try context.reveal(MoneyAccessibilityID.savingsStanding)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.savingsStanding, contains: ["€584.00", "€2,084.00"])
          try context.expectLabel(MoneyAccessibilityID.savingsPace, contains: ["€194.67"])
          try context.waitFor(MoneyAccessibilityID.savingsLiveMonth)
          try context.expectSavingsMonths()
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSetACategoryEssential() throws {
    try Flow(
      id: "memoir.savings.essential-category", title: "A category's Essential toggle and its default", app: "Memoir", checklist: ["14.11"], tags: ["money", "savings"],
      launch: Self.moneyHistory, coverageExemptions: Self.menuButtons,
      steps: [
        Step("Open Pets' menu", expected: "Pets is essential by the owner's choice.") { context in
          try context.openCategories()
          try context.tapRevealed(MoneyAccessibilityID.categoryRowMenu("pets"))
        } assertions: { context in
          try context.expectEssential("pets", true)
          try context.waitFor(MoneyAccessibilityID.categoryRowDefault("pets"))
        },
        Step("Use the Default", expected: "Clearing the choice returns the built-in default.") { context in
          try context.tap(MoneyAccessibilityID.categoryRowDefault("pets"))
          try context.waitForAbsence(MoneyAccessibilityID.categoryRowDefault("pets"))
          try context.tapRevealed(MoneyAccessibilityID.categoryRowMenu("pets"))
        } assertions: { context in
          try context.expectEssential("pets", false)
          try context.waitForAbsence(MoneyAccessibilityID.categoryRowDefault("pets"), timeout: 2)
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class MemoirSpendingFlows: MemoirMoneyFlowCase {
  @MainActor
  func testShouldLimitHowFarATripMayStartBack() throws {
    try Flow(
      id: "memoir.trips.start-window", title: "A trip may start at most three days back", app: "Memoir", checklist: ["13.4"], tags: ["money", "trips"],
      launch: Self.everythingDefault, devices: Self.calendarDevices, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Try a trip starting four days ago", expected: "The first is refused: nothing earlier than three days ago can be chosen.", coverageExemptions: Self.systemCalendar) {
          context in
          try context.openBudgets()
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
      id: "memoir.trips.no-overlap", title: "A trip overlapping another is flagged while typing, naming it", app: "Memoir", checklist: ["13.5"], tags: ["money", "trips"],
      launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Create a second trip overlapping the first", expected: "The dates say which trip they share a day with, and Save stays off.") { context in
          try context.openBudgets()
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
      id: "memoir.trips.expenses-and-deletion", title: "Expenses in a trip's currency count in it; deleting the trip releases them", app: "Memoir",
      checklist: ["13.6", "13.7", "13.8"], tags: ["money", "trips"], launch: Self.moneyHistory, coverageExemptions: Self.menuButtons,
      steps: [
        Step("Add a kroner expense inside the trip", expected: "The chip prefills the trip.") { context in
          try context.openMoney()
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
          try context.tap(MoneyAccessibilityID.overviewAddExpense)
          try context.enter("100", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("DKK", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.enter("Taxi", into: MoneyAccessibilityID.expenseFormNote)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.budgetChipReasonTrip)
        },
        Step("Save it", expected: "The expense is saved.") { context in
          try context.tap(MoneyAccessibilityID.expenseFormSave)
          try context.waitFor(MoneyAccessibilityID.overviewAddExpense)
        },
        Step("Add a euro expense inside the trip", expected: "The chip prefills Home, since the trip counts only kroner.") { context in
          try context.tap(MoneyAccessibilityID.overviewAddExpense)
          try context.enter("10", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("EUR", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.enter("Coffee", into: MoneyAccessibilityID.expenseFormNote)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.budgetChipReasonHome)
        },
        Step("Save it and read the trip", expected: "The trip counts the kroner one; Home counts the euro one.") { context in
          try context.tap(MoneyAccessibilityID.expenseFormSave)
          try context.waitFor(MoneyAccessibilityID.overviewAddExpense)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(trip), contains: ["DKK 622.00", "DKK 2,500.00"])
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), from: home.text, by: 10)
        },
        Step("Override the euro one's chip to the trip", expected: "The override is kept when the expense is reopened, and the trip counts it at the day's kroner rate.") {
          context in
          try context.tapRevealed(MoneyAccessibilityID.expenseRow(try context.expenseRow(named: "Coffee")))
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
          try context.openBudgets()
          try context.expectLabel(MoneyAccessibilityID.budgetRow(trip), contains: ["DKK 696.57"])
          try context.tapRevealed(MoneyAccessibilityID.budgetRow(trip))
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
          try context.tapRevealed(MoneyAccessibilityID.budgetRow(ScenarioRecord.home))
          try context.waitFor(MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormDelete, timeout: 2)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormName, timeout: 2)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldRefundPartAndRestOfAnExpense() throws {
    let expense = Captured()
    let spent = Captured()
    try Flow(
      id: "memoir.refunds.part-and-rest", title: "Refund part of an expense, then the rest", app: "Memoir", checklist: ["13.11", "13.12"], tags: ["money", "refunds"],
      launch: Self.everythingDefault, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Add an expense", expected: "The expense is on the list and the month's total rises by it.") { context in
          try context.openMoney()
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewSpentTotal("EUR"))
          try context.addExpense(amount: "100", note: "Shoes")
        } assertions: { context in
          expense.text = try context.expenseRow(named: "Shoes").uuidString
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: 100)
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewSpentTotal("EUR"))
        },
        Step("Refund more than the amount", expected: "Refused inline.") { context in
          try context.tapRevealed(MoneyAccessibilityID.expenseRow(try expense.id()))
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
          try context.navigateBack()
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: -30)
        },
        Step("Refund the rest from the row's menu", expected: "After the full refund the expense shows Refunded and offers no refund.") { context in
          let row = try expense.id()
          try context.openMenu(of: MoneyAccessibilityID.expenseRow(row))
          try context.tap(MoneyAccessibilityID.expenseRowRefund(row))
          try context.tap(MoneyAccessibilityID.refundSave)
          try context.waitForAbsence(MoneyAccessibilityID.refundSave)
          try context.tapRevealed(MoneyAccessibilityID.expenseRow(row))
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expenseRefundedBadgeFull)
          try context.waitForAbsence(MoneyAccessibilityID.expenseRefund, timeout: 5)
          try context.expectRefundLines(2)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCountASubscriptionCycleInItsBudget() throws {
    let kroner = ScenarioRecord.id(.budget, "everything-default", "kroner")
    let home = Captured()
    let krone = Captured()
    try Flow(
      id: "memoir.budgets.subscription-override", title: "A subscription's budget override holds for its cycles", app: "Memoir", checklist: ["13.15"],
      tags: ["money", "budgets"], launch: Self.everythingDefault, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Add a kroner subscription counted in Home", expected: "The subscription is saved with its override.") { context in
          try context.openMoney()
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
          krone.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(kroner))
          try context.tapRevealed(MoneyAccessibilityID.overviewSubscriptionsAll)
          try context.tap(MoneyAccessibilityID.subscriptionsAdd)
          try context.enter("Streaming", into: MoneyAccessibilityID.subscriptionFormName)
          try context.enter("100", into: MoneyAccessibilityID.subscriptionFormAmount)
          try context.choose("DKK", in: MoneyAccessibilityID.subscriptionFormCurrency)
          try context.choose("Home · EUR", in: MoneyAccessibilityID.budgetChipPicker)
          try context.tap(MoneyAccessibilityID.subscriptionFormSave)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.subscriptionRow(try context.subscriptionRow(named: "Streaming")))
        },
        Step("Confirm its cycle", expected: "The cycle's expense counts in Home, not in the kroner budget.") { context in
          try context.tapRevealed(MoneyAccessibilityID.subscriptionRowConfirm(try context.subscriptionRow(named: "Streaming")))
          try context.waitFor(MoneyAccessibilityID.subscriptionsNotice)
          try context.openMoney()
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), from: home.text, by: Decimal(string: "13.41") ?? 0)
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(kroner), contains: [krone.text])
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["€13.41"])
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
        },
        Step("Delete the subscription", expected: "The subscription's cost goes; the cycle's expense still counts in Home.") { context in
          try context.tapRevealed(MoneyAccessibilityID.overviewSubscriptionsAll)
          try context.tapRevealed(MoneyAccessibilityID.subscriptionRow(try context.subscriptionRow(named: "Streaming")))
          try context.tapRevealed(MoneyAccessibilityID.subscriptionFormDelete)
          try context.tap(MoneyAccessibilityID.subscriptionFormDeleteConfirm)
          try context.waitForAbsence(MoneyAccessibilityID.subscriptionFormDelete)
          try context.openMoney()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["€0.00"])
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), contains: [home.text])
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(kroner), contains: [krone.text])
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class MemoirGoalFlows: MemoirMoneyFlowCase {
  @MainActor
  func testShouldLimitGoalsAndReorderThem() throws {
    let lisbon = ScenarioRecord.id(.goal, "money-history", "lisbon")
    let headphones = ScenarioRecord.id(.goal, "money-history", "headphones")
    try Flow(
      id: "memoir.goals.limit-and-order", title: "At most three active goals, reordered from a row's menu", app: "Memoir", checklist: ["14.2"],
      tags: ["money", "goals"], launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Create a third goal", expected: "The third goal is accepted.") { context in
          try context.openGoals()
          try context.expectEnabled(MoneyAccessibilityID.goalsAdd)
          try context.tap(MoneyAccessibilityID.goalsAdd)
          try context.enter("Camera", into: MoneyAccessibilityID.goalFormName)
          try context.enter("900", into: MoneyAccessibilityID.goalFormTarget)
          try context.tap(MoneyAccessibilityID.goalFormSave)
          try context.waitFor(MoneyAccessibilityID.goalsAdd)
        } assertions: { context in
          try context.expectText("Camera")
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
      id: "memoir.goals.forecast", title: "A goal with a pace shows its forecast and progress", app: "Memoir", checklist: ["14.3"], tags: ["money", "goals"],
      launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Open a goal with a pace", expected: "The forecast says when, or what would help; the ring reads the goal's progress.") { context in
          try context.openGoals()
          try context.tapRevealed(MoneyAccessibilityID.goalRow(lisbon))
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
      id: "memoir.goals.date-in-future", title: "A goal's target date cannot be in the past", app: "Memoir", checklist: ["14.4"], tags: ["money", "goals"],
      launch: Self.moneyHistory, devices: Self.calendarDevices, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Set a target date in the past", expected: "A date before today cannot be chosen; today and later can.", coverageExemptions: Self.systemCalendar) {
          context in
          try context.openGoals()
          try context.tapRevealed(MoneyAccessibilityID.goalRow(headphones))
          try context.tap(MoneyAccessibilityID.goalEdit)
          try context.toggleRevealed(MoneyAccessibilityID.goalFormHasDate)
          try context.openCalendar(MoneyAccessibilityID.goalFormDate, showing: "June 2026")
        } assertions: { context in
          try context.expectDayDisabled("June 14")
          try context.expectDayEnabled("June 16")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldDrawOnSavingsOnlyForOneOffs() throws {
    let savings = Captured()
    let home = Captured()
    try Flow(
      id: "memoir.savings.pay-from-savings", title: "Only a one-off expense can draw on savings", app: "Memoir", checklist: ["14.5", "14.6"],
      tags: ["money", "savings"], launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Draw on savings for a small expense", expected: "Refused: only a one-off can draw on savings.") { context in
          try context.openMoney()
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
          savings.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding)
          try context.tap(MoneyAccessibilityID.overviewAddExpense)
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
        Step("Save the draw", expected: "The budget counts the expense without the part drawn, and the savings card falls by it.") { context in
          try context.tap(MoneyAccessibilityID.expenseFormSave)
          try context.waitFor(MoneyAccessibilityID.overviewAddExpense)
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), from: home.text, by: 2_900)
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding, from: savings.text, by: -100)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldNotBuyAGoalWithoutAnExpense() throws {
    let headphones = ScenarioRecord.id(.goal, "money-history", "headphones")
    try Flow(
      id: "memoir.goals.bought-needs-expense", title: "A goal no expense names cannot be marked bought", app: "Memoir", checklist: ["14.9"], tags: ["money", "goals"],
      launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Mark a goal bought with no expense naming it", expected: "Refused: no expense buys it yet.") { context in
          try context.openGoals()
          try context.tapRevealed(MoneyAccessibilityID.goalRow(headphones))
          try context.tapRevealed(MoneyAccessibilityID.goalMarkBought)
          try context.tap(MoneyAccessibilityID.goalConfirm)
        } assertions: { context in
          try context.expectErrorCode(MoneyAccessibilityID.goalFailure, FinanceCode.goalNotPurchased)
          try context.waitFor(MoneyAccessibilityID.goalMarkBought)
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldBuyAGoalAfterCoolingOff() throws {
    let bike = ScenarioRecord.id(.goal, "goal-ready", "bike")
    let coins = Captured()
    let savings = Captured()
    let kayak = Captured()
    try Flow(
      id: "memoir.goals.bought", title: "A goal named on an expense after the cooling-off is marked bought", app: "Memoir", checklist: ["14.8"],
      tags: ["money", "goals"], launch: Self.goalReady, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Read the hero's coins and savings", expected: "The five closes and the bike's milestones are already paid; the purchase is not.") { context in
          try context.openToday()
          coins.text = try context.labelText(of: TodayAccessibilityID.heroCardCoins)
          try context.openMoney()
          savings.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding)
        } assertions: { context in
          try context.expectNumber(in: coins.text, is: GoalReadyCoins.beforePurchase)
        },
        Step("Add a second goal after the bike", expected: "It fills from what the bike leaves of savings.") { context in
          try context.openGoals()
          try context.tap(MoneyAccessibilityID.goalsAdd)
          try context.enter("Kayak", into: MoneyAccessibilityID.goalFormName)
          try context.enter("1000", into: MoneyAccessibilityID.goalFormTarget)
          try context.tap(MoneyAccessibilityID.goalFormSave)
          try context.waitFor(MoneyAccessibilityID.goalsAdd)
          kayak.text = try context.goalRow(named: "Kayak").uuidString
          try context.tapRevealed(MoneyAccessibilityID.goalRow(try kayak.id()))
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.goalProgress, contains: ["€84.00"])
        },
        Step("Mark the bike bought from its screen", expected: "The goal moves to bought and its reward shows.") { context in
          try context.navigateBack()
          try context.tapRevealed(MoneyAccessibilityID.goalRow(bike))
          try context.tapRevealed(MoneyAccessibilityID.goalMarkBought)
          try context.tap(MoneyAccessibilityID.goalConfirm)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.goalNoticeRewarded)
          try context.waitForAbsence(MoneyAccessibilityID.goalMarkBought, timeout: 5)
        },
        Step("Open the second goal", expected: "The bike is listed as bought, and what its fill held beyond its draw goes to the next goal.") { context in
          try context.navigateBack()
          try context.waitFor(MoneyAccessibilityID.goalSettledRow(bike))
          try context.tapRevealed(MoneyAccessibilityID.goalRow(try kayak.id()))
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.goalProgress, contains: ["€104.00"])
        },
        Step("Read the hero and savings again", expected: "The purchase reward is paid once and no milestone again; the savings tally doesn't move.") { context in
          try context.openToday()
        } assertions: { context in
          try context.expectNumberChange(of: TodayAccessibilityID.heroCardCoins, from: coins.text, by: GoalReadyCoins.purchaseWithinTarget)
          try context.openMoney()
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding, from: savings.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldWaitOutTheCoolingOff() throws {
    try Flow(
      id: "memoir.goals.cooling-off", title: "A goal created today cannot be bought before its cooling-off ends", app: "Memoir", checklist: ["14.7"],
      tags: ["money", "goals"], launch: Self.moneyHistory, devices: Self.calendarDevices, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Create a goal today", expected: "The goal is saved.") { context in
          try context.openGoals()
          try context.tap(MoneyAccessibilityID.goalsAdd)
          try context.enter("Camera", into: MoneyAccessibilityID.goalFormName)
          try context.enter("50", into: MoneyAccessibilityID.goalFormTarget)
          try context.tap(MoneyAccessibilityID.goalFormSave)
          try context.waitFor(MoneyAccessibilityID.goalsAdd)
        } assertions: { context in
          try context.expectText("Camera")
        },
        Step("Try to date its purchase ahead", expected: "A purchase cannot be dated after today.", coverageExemptions: Self.systemCalendar) { context in
          try context.openMoney()
          try context.tap(MoneyAccessibilityID.overviewAddExpense)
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

  @MainActor
  func testShouldReturnARefundedDrawToSavings() throws {
    let purchase = ScenarioRecord.id(.expense, "goal-ready", "bike-shop")
    let savings = Captured()
    try Flow(
      id: "memoir.savings.refund-returns", title: "Refunding an expense that drew on savings returns the draw", app: "Memoir", checklist: ["14.10"],
      tags: ["money", "savings"], launch: Self.goalReady, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Refund the expense that drew on savings", expected: "The part that no longer fits is said to return to savings.") { context in
          try context.openMoney()
          savings.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding)
          try context.tapRevealed(MoneyAccessibilityID.expenseRow(purchase))
          try context.tap(MoneyAccessibilityID.expenseRefund)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.refundReturnedNote, contains: ["€480.00"])
        },
        Step("Save the refund", expected: "Savings rise by the returned part in the same write.") { context in
          try context.tap(MoneyAccessibilityID.refundSave)
          try context.waitFor(MoneyAccessibilityID.expenseRefundedBadgeFull)
          try context.navigateBack()
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding, from: savings.text, by: 480)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSayWhenAGoalEarnsNoRewards() throws {
    try Flow(
      id: "memoir.goals.no-rewards", title: "A small goal earns no milestone rewards", app: "Memoir", checklist: ["14.12"], tags: ["money", "goals"],
      launch: Self.moneyHistory, coverageExemptions: Self.datePickerParts,
      steps: [
        Step("Create a goal below a quarter of Home's limit", expected: "The goal screen says it earns no rewards.") { context in
          try context.openGoals()
          try context.tap(MoneyAccessibilityID.goalsAdd)
          try context.enter("Book", into: MoneyAccessibilityID.goalFormName)
          try context.enter("100", into: MoneyAccessibilityID.goalFormTarget)
          try context.tap(MoneyAccessibilityID.goalFormSave)
          try context.waitFor(MoneyAccessibilityID.goalsAdd)
          try context.tapRevealed(MoneyAccessibilityID.goalRow(try context.goalRow(named: "Book")))
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.goalRewardsBelowMinimum, contains: ["€375.00"])
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldShowTheGoalInTheWeeklyReview() throws {
    try Flow(
      id: "memoir.goals.weekly-review", title: "The weekly review shows the first active goal", app: "Memoir", checklist: ["14.13"], tags: ["money", "goals"],
      launch: Self.moneyHistory, coverageExemptions: Self.menuButtons,
      steps: [
        Step("Open the weekly review's money step", expected: "The goal section shows its progress, pace and forecast.") { context in
          try context.openWeeklyReview()
          try context.tapRevealed(ReflectAccessibilityID.reviewContinue)
          try context.reveal(ReflectAccessibilityID.reviewGoal)
        } assertions: { context in
          try context.expectContent(of: ReflectAccessibilityID.reviewGoal, contains: ["Weekend in Lisbon", "73%", "August 2026", "€194.67"])
        }
      ]
    ).run(in: self)
  }
}

nonisolated final class MemoirPresetFlows: MemoirMoneyFlowCase {
  @MainActor fileprivate static var coffee: UUID { ScenarioRecord.id(.preset, "everything-default", "coffee") }
  @MainActor fileprivate static var shawarma: UUID { ScenarioRecord.id(.preset, "everything-default", "shawarma") }

  @MainActor
  func testShouldSaveAnExpenseAsAPreset() throws {
    let expense = Captured()
    try Flow(
      id: "memoir.presets.save-from-expense", title: "An expense saved as a preset shows in Money's Presets", app: "Memoir", checklist: ["19.1"], tags: ["money", "presets"],
      launch: Self.everythingDefault, coverageExemptions: Self.menuButtons,
      steps: [
        Step("Add an expense", expected: "The expense is on the list.") { context in
          try context.addExpense(amount: "12.50", note: "Falafel")
        } assertions: { context in
          expense.text = try context.expenseRow(named: "Falafel").uuidString
        },
        Step("Save it as a preset from its detail", expected: "The preset form opens with the expense's note and amount.") { context in
          try context.tapRevealed(MoneyAccessibilityID.expenseRow(try expense.id()))
          try context.tap(MoneyAccessibilityID.expenseMore)
          try context.tap(MoneyAccessibilityID.expenseSaveAsPreset)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.presetFormName)
          try context.requireValue(MoneyAccessibilityID.presetFormName, "Falafel", because: "the preset starts from the expense's note")
        },
        Step("Save the preset", expected: "The form closes.") { context in
          try context.tap(MoneyAccessibilityID.presetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.presetFormSave)
        } assertions: { _ in
        },
        Step("Open Money's Presets", expected: "The new preset is listed with its price, after the two seeded ones.") { context in
          try context.openMoney()
          try context.tapRevealed(MoneyAccessibilityID.overviewPresetsEdit)
          try context.waitFor(MoneyAccessibilityID.presetsAdd)
        } assertions: { context in
          let falafel = try context.presetRow(named: "Falafel")
          try context.expectLabel(MoneyAccessibilityID.presetRow(falafel), contains: ["Falafel", "€12.50"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLogAPresetFromTheLogSheetAndUndoIt() throws {
    let spent = Captured()
    try Flow(
      id: "memoir.presets.log-sheet-undo", title: "A preset logged from the Log sheet shows a toast whose Undo deletes the expense", app: "Memoir", checklist: ["19.2", "19.3"],
      tags: ["money", "presets"], launch: Self.everythingDefault, coverageExemptions: Self.menuButtons,
      steps: [
        Step("Open the Log sheet", expected: "The sheet lists the presets before its other choices.") { context in
          try context.openMoney()
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewSpentTotal("EUR"))
          try context.tap(NavigationAccessibilityID.toolbarLog)
        } assertions: { context in
          try context.waitFor(NavigationAccessibilityID.logSheetPreset(Self.coffee.uuidString))
        },
        Step(
          "Tap Coffee, then Undo on its toast", expected: "A toast offers Undo and spending rises by €3.50; Undo removes the expense and spending is what it was."
        ) { context in
          try context.tap(NavigationAccessibilityID.logSheetPreset(Self.coffee.uuidString))
          try context.waitFor(MoneyAccessibilityID.presetToastUndo)
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: Decimal(string: "3.50") ?? 0)
          try context.tap(MoneyAccessibilityID.presetToastUndo)
        } assertions: { context in
          try context.waitForAbsence(MoneyAccessibilityID.presetToastUndo)
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLogSeveralOfAPresetThroughTheQuantitySheet() throws {
    try Flow(
      id: "memoir.presets.quantity", title: "Logging 3 of a preset that asks how many writes one expense with the total", app: "Memoir", checklist: ["19.4"],
      tags: ["money", "presets"], launch: Self.everythingDefault, coverageExemptions: Self.menuButtons,
      steps: [
        Step("Tap Shawarma on Money", expected: "A sheet asks how many and shows the total.") { context in
          try context.openMoney()
          try context.tapRevealed(MoneyAccessibilityID.presetChip(Self.shawarma))
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.presetQuantityField)
          try context.expectLabel(MoneyAccessibilityID.presetQuantityTotal, contains: ["€8.00"])
        },
        Step("Ask for 3", expected: "The total reads 3 × €8.00 = €24.00.") { context in
          try context.clearAndEnter("3", into: MoneyAccessibilityID.presetQuantityField)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.presetQuantityTotal, contains: ["3", "€24.00"])
        },
        Step("Log it", expected: "The list holds one expense, “3 × Shawarma”, for €24.00.") { context in
          try context.tap(MoneyAccessibilityID.presetQuantityLog)
          try context.waitForAbsence(MoneyAccessibilityID.presetQuantityLog)
        } assertions: { context in
          let row = try context.expenseRow(named: "3 × Shawarma")
          try context.expectLabel(MoneyAccessibilityID.expenseRow(row), contains: ["24.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldReorderPresets() throws {
    try Flow(
      id: "memoir.presets.reorder", title: "Move Down and Move Up reorder the presets", app: "Memoir", checklist: ["19.5"], tags: ["money", "presets"],
      launch: Self.everythingDefault, coverageExemptions: Self.menuButtons,
      steps: [
        Step("Open Presets", expected: "Coffee is listed above Shawarma.") { context in
          try context.openMoney()
          try context.tapRevealed(MoneyAccessibilityID.overviewPresetsEdit)
          try context.waitFor(MoneyAccessibilityID.presetsAdd)
        } assertions: { context in
          try context.expectAbove(MoneyAccessibilityID.presetRow(Self.coffee), MoneyAccessibilityID.presetRow(Self.shawarma))
        },
        Step("Move Coffee down", expected: "Shawarma is above Coffee.") { context in
          try context.openMenu(of: MoneyAccessibilityID.presetRow(Self.coffee))
          try context.tap(MoneyAccessibilityID.presetRowMoveDown(Self.coffee))
        } assertions: { context in
          try context.waitUntil("Shawarma above Coffee") {
            let top = context.element(MoneyAccessibilityID.presetRow(Self.shawarma)).frame.minY
            return top < context.element(MoneyAccessibilityID.presetRow(Self.coffee)).frame.minY
          }
        },
        Step("Move Coffee up", expected: "Coffee is above Shawarma again.") { context in
          try context.openMenu(of: MoneyAccessibilityID.presetRow(Self.coffee))
          try context.tap(MoneyAccessibilityID.presetRowMoveUp(Self.coffee))
        } assertions: { context in
          try context.waitUntil("Coffee above Shawarma") {
            let top = context.element(MoneyAccessibilityID.presetRow(Self.coffee)).frame.minY
            return top < context.element(MoneyAccessibilityID.presetRow(Self.shawarma)).frame.minY
          }
        },
      ]
    ).run(in: self)
  }
}

/// goal-ready's coins under the standard ruleset (`MoneyRules.standard`): Jan and Feb closed within the limit (3 each) and Mar to May within a typical
/// month (8 each), and the period closer pays the bike's due milestones at launch (only 100% carries coins, 5); buying within the target pays 5.
private enum GoalReadyCoins {
  static let beforePurchase = 3 + 3 + 8 + 8 + 8 + 5
  static let purchaseWithinTarget = 5
}

/// The error codes `PresentedError` shows under a refusal, which flows match instead of its words.
private enum FinanceCode {
  static let notOneOff = "memoir_finance.not_one_off"
  static let goalNotPurchased = "memoir_finance.goal_not_purchased"
  static let coolingOffNotMet = "memoir_finance.cooling_off_not_met"
}

/// A value one step reads for a later step to compare with.
private final class Captured {
  var text = ""

  func id(file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    guard let id = UUID(uuidString: text) else { throw FlowExpectationFailure("No row id was captured (“\(text)”)", file: file, line: line) }
    return id
  }
}

enum ScenarioRecord: String {
  case budget
  case goal
  case expense
  case preset

  // Must match MemoirUITestScenario.recordID and BudgetRecord.homeID, which the UI-test target can't link; a drift fails the flows loudly.
  static let home = derivedID("com.shadow.library.memoircore.home-budget", "home")

  static func id(_ purpose: ScenarioRecord, _ scenario: String, _ key: String) -> UUID {
    derivedID("com.shadow.library.memoircore.uitest.\(purpose.rawValue)", "\(scenario).\(key)")
  }
}

enum MoneyRowPrefix {
  private static let probe = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

  static let expense = String(MoneyAccessibilityID.expenseRow(probe).dropLast(probe.uuidString.count))
  static let goal = String(MoneyAccessibilityID.goalRow(probe).dropLast(probe.uuidString.count))
  static let preset = String(MoneyAccessibilityID.presetRow(probe).dropLast(probe.uuidString.count))
  static let subscription = String(MoneyAccessibilityID.subscriptionRow(probe).dropLast(probe.uuidString.count))
  static let savingsMonth = MoneyAccessibilityID.savingsMonth("")
  static let refundLine = MoneyAccessibilityID.expenseRefundLine("")
}

extension FlowContext {
  fileprivate func openMoney(file: StaticString = #filePath, line: UInt = #line) throws {
    try open(tab: "money", destination: "money", file: file, line: line)
    try waitFor(MoneyAccessibilityID.overviewAddExpense, file: file, line: line)
  }

  fileprivate func openToday(file: StaticString = #filePath, line: UInt = #line) throws {
    try open(tab: "today", destination: "today", file: file, line: line)
    try waitFor(TodayAccessibilityID.heroCardCoins, file: file, line: line)
  }

  /// A screen pushed in the tab, or under the sidebar row already chosen, is then left through its back buttons, so the destination shows its root.
  private func open(tab: String, destination: String, file: StaticString, line: UInt) throws {
    let item = device.choose(phone: NavigationAccessibilityID.tab(tab), mac: NavigationAccessibilityID.sidebarRow(destination))
    guard element(item).waitForExistence(timeout: FlowContext.defaultTimeout) else {
      throw FlowExpectationFailure("\(item) is not on screen: the \(tab) tab or row came up without its identifier", file: file, line: line)
    }
    try closeSettingsWindow(file: file, line: line)
    try tap(item, file: file, line: line)
    let back = backButton
    for _ in 0..<6 {
      guard back.waitForExistence(timeout: 1), back.isHittable else { return }
      back.tapOrClick()
      _ = back.waitForNonExistence(timeout: 1)
    }
  }

  fileprivate func openGoals() throws {
    try openMoney()
    try tapRevealed(MoneyAccessibilityID.goalsCardManage)
    try waitFor(MoneyAccessibilityID.goalsAdd)
  }

  fileprivate func openBudgets() throws {
    try openMoney()
    try tapRevealed(MoneyAccessibilityID.overviewBudgetsManage)
    try waitFor(MoneyAccessibilityID.budgetsAdd)
  }

  fileprivate func openHomeBudget() throws {
    try openBudgets()
    try tapRevealed(MoneyAccessibilityID.budgetRow(ScenarioRecord.home))
    try waitFor(MoneyAccessibilityID.budgetFormLimit)
  }

  fileprivate func openCategories() throws {
    try openMoney()
    try tapRevealed(MoneyAccessibilityID.overviewCategoriesManage)
  }

  fileprivate func openWeeklyReview() throws {
    switch device.kind {
    case .phone:
      try openReflect("weeklyReview")
    case .pad, .mac:
      try openSidebarRow("weeklyReview")
    }
  }

  fileprivate func addExpense(
    amount: String, note: String, currency: String? = nil, day: String? = nil, file: StaticString = #filePath, line: UInt = #line
  ) throws {
    try openMoney(file: file, line: line)
    try tap(MoneyAccessibilityID.overviewAddExpense, file: file, line: line)
    try enter(amount, into: MoneyAccessibilityID.expenseFormAmount, file: file, line: line)
    if let currency { try choose(currency, in: MoneyAccessibilityID.expenseFormCurrency, file: file, line: line) }
    if let day {
      try openCalendar(MoneyAccessibilityID.expenseFormDate, showing: "June 2026", file: file, line: line)
      try chooseDay(day, file: file, line: line)
      try closeCalendar(file: file, line: line)
    }
    try enter(note, into: MoneyAccessibilityID.expenseFormNote, file: file, line: line)
    try tap(MoneyAccessibilityID.expenseFormSave, file: file, line: line)
    try waitFor(MoneyAccessibilityID.overviewAddExpense, file: file, line: line)
  }

  fileprivate func tapRevealed(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try tap(identifier, file: file, line: line)
  }

  fileprivate func toggleRevealed(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try toggle(identifier, file: file, line: line)
  }

  fileprivate func enter(_ text: String, into identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try type(text, into: identifier, file: file, line: line)
  }

  /// A click on the Mac puts the caret where it lands, so the Mac selects the whole field first.
  fileprivate func clearAndEnter(_ text: String, into identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let field = try reveal(identifier, file: file, line: line)
    try tap(identifier, file: file, line: line)
    #if os(macOS)
      field.typeKey("a", modifierFlags: .command)
      field.typeText(text)
    #else
      let typed = (field.value as? String) ?? ""
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count + 2) + text)
    #endif
  }

  /// A segmented picker's segments are buttons on the phone and radio buttons on the Mac.
  fileprivate func tapSegment(_ title: String, of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let picker = try reveal(identifier, file: file, line: line)
    let segment = device.kind == .mac ? picker.radioButtons[title] : picker.buttons[title]
    guard segment.waitForExistence(timeout: FlowContext.defaultTimeout) else {
      throw FlowExpectationFailure("“\(title)” is not a segment of \(identifier)", file: file, line: line)
    }
    segment.tapOrClick()
  }

  /// Picks the option that starts with `option`: a button labelled so on the phone, an item of the picker's own menu titled so on the Mac.
  fileprivate func choose(_ option: String, in picker: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try tapRevealed(picker, file: file, line: line)
    let item = device.choose(
      phone: app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT (identifier == %@)", option, picker)),
      mac: element(picker).menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", option))
    ).firstMatch
    guard item.waitForExistence(timeout: FlowContext.defaultTimeout) else { throw FlowExpectationFailure("\(picker) offers no option “\(option)”", file: file, line: line) }
    item.tapOrClick()
  }

  /// A context menu opens on a long press on the phone and a right click on the Mac.
  fileprivate func openMenu(of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let target = try reveal(identifier, file: file, line: line)
    #if os(macOS)
      target.rightClick()
    #else
      target.press(forDuration: 1.2)
    #endif
  }

  fileprivate func navigateBack(file: StaticString = #filePath, line: UInt = #line) throws {
    let back = backButton
    guard back.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No back button is on screen", file: file, line: line) }
    back.tapOrClick()
  }

  /// A compact date picker opens its calendar from the button inside it; the calendar then steps to `month` ("June 2026").
  fileprivate func openCalendar(_ identifier: String, showing month: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let picker = try reveal(identifier, file: file, line: line)
    let button = picker.buttons.firstMatch
    (button.exists ? button : picker).tapOrClick()
    let shown = app.buttons.matching(identifier: "DatePicker.Show").firstMatch
    guard shown.waitForExistence(timeout: FlowContext.defaultTimeout) else { throw FlowExpectationFailure("\(identifier) opened no calendar", file: file, line: line) }
    guard let target = Self.month(month) else { throw FlowExpectationFailure("“\(month)” is not a month", file: file, line: line) }
    for _ in 0..<24 {
      let current = (shown.value as? String) ?? ""
      if current == month { return }
      guard let showing = Self.month(current) else { throw FlowExpectationFailure("The calendar shows “\(current)”", file: file, line: line) }
      app.buttons.matching(identifier: showing > target ? "DatePicker.PreviousMonth" : "DatePicker.NextMonth").firstMatch.tapOrClick()
    }
    throw FlowExpectationFailure("The calendar never showed \(month)", file: file, line: line)
  }

  fileprivate func closeCalendar(file: StaticString = #filePath, line: UInt = #line) throws {
    let dismiss = app.buttons.matching(identifier: "PopoverDismissRegion").firstMatch
    guard dismiss.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No calendar is open", file: file, line: line) }
    dismiss.tapOrClick()
  }

  fileprivate func expectDayDisabled(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    guard try !day(text, file: file, line: line).isEnabled else { throw FlowExpectationFailure("\(text) can be chosen", file: file, line: line) }
  }

  fileprivate func expectDayEnabled(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    guard try day(text, file: file, line: line).isEnabled else { throw FlowExpectationFailure("\(text) cannot be chosen", file: file, line: line) }
  }

  fileprivate func chooseDay(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let day = try day(text, file: file, line: line)
    guard day.isEnabled else { throw FlowExpectationFailure("\(text) cannot be chosen", file: file, line: line) }
    day.tapOrClick()
  }

  private func day(_ text: String, file: StaticString, line: UInt) throws -> XCUIElement {
    let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    guard day.waitForExistence(timeout: 5) else {
      let days = app.datePickers.buttons.allElementsBoundByIndex.map(\.label)
      throw FlowExpectationFailure("The calendar shows no day “\(text)”: \(days)", file: file, line: line)
    }
    return day
  }

  fileprivate func labelText(of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
    Self.text(of: try reveal(identifier, file: file, line: line))
  }

  fileprivate func expectLabel(
    _ identifier: String, contains needles: [String], excludes: [String] = [], timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line
  ) throws {
    try reveal(identifier, file: file, line: line)
    let deadline = Date().addingTimeInterval(timeout)
    var label = Self.text(of: element(identifier))
    while Date() < deadline, !(needles.allSatisfy(label.contains) && !excludes.contains(where: label.contains)) {
      Thread.sleep(forTimeInterval: 0.25)
      label = Self.text(of: element(identifier))
    }
    guard needles.allSatisfy(label.contains) else {
      throw FlowExpectationFailure("\(identifier) reads “\(label)”, which lacks \(needles.filter { !label.contains($0) })", file: file, line: line)
    }
    guard !excludes.contains(where: label.contains) else {
      throw FlowExpectationFailure("\(identifier) reads “\(label)”, which holds \(excludes.filter(label.contains))", file: file, line: line)
    }
  }

  fileprivate func expectErrorCode(_ identifier: String, _ code: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    let deadline = Date().addingTimeInterval(10)
    var value = ""
    repeat {
      let failure = element(identifier)
      value = ([failure] + failure.descendants(matching: .any).allElementsBoundByIndex).compactMap(\.textValue).joined(separator: " ")
      if value.contains(code) { return }
      Thread.sleep(forTimeInterval: 0.25)
    } while Date() < deadline
    throw FlowExpectationFailure("\(identifier) holds the value “\(value)”, which lacks the code \(code)", file: file, line: line)
  }

  /// Several notes share one identifier; one of them must hold `needle`.
  fileprivate func expectNote(_ identifier: String, contains needle: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    let notes = app.descendants(matching: .any).matching(identifier: identifier)
    let deadline = Date().addingTimeInterval(10)
    var labels = [String]()
    repeat {
      labels = notes.allElementsBoundByIndex.map { Self.plain($0.displayedText) }
      if labels.contains(where: { $0.contains(needle) }) { return }
      Thread.sleep(forTimeInterval: 0.25)
    } while Date() < deadline
    throw FlowExpectationFailure("No \(identifier) holds “\(needle)”: \(labels)", file: file, line: line)
  }

  fileprivate func expectContent(of identifier: String, contains needles: [String], file: StaticString = #filePath, line: UInt = #line) throws {
    let container = try reveal(identifier, file: file, line: line)
    let text = container.descendants(matching: .any).allElementsBoundByIndex.map { Self.plain($0.displayedText) }.joined(separator: " | ")
    let missing = needles.filter { !text.contains($0) }
    guard missing.isEmpty else { throw FlowExpectationFailure("\(identifier) reads “\(text)”, which lacks \(missing)", file: file, line: line) }
  }

  /// The first euro amount in the element's text moves by `delta` from what it read before.
  fileprivate func expectChange(of identifier: String, from before: String, by delta: Decimal, file: StaticString = #filePath, line: UInt = #line) throws {
    guard let start = Self.firstEuros(in: before) else { throw FlowExpectationFailure("“\(before)” holds no euro amount", file: file, line: line) }
    try reveal(identifier, file: file, line: line)
    let deadline = Date().addingTimeInterval(10)
    var label = Self.text(of: element(identifier))
    while Date() < deadline, Self.firstEuros(in: label).map({ $0 - start }) != delta {
      Thread.sleep(forTimeInterval: 0.25)
      label = Self.text(of: element(identifier))
    }
    guard Self.firstEuros(in: label).map({ $0 - start }) == delta else {
      throw FlowExpectationFailure("\(identifier) went from “\(before)” to “\(label)”, not by €\(delta)", file: file, line: line)
    }
  }

  fileprivate func expectText(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let match = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    guard match.waitForExistence(timeout: FlowContext.defaultTimeout) else { throw FlowExpectationFailure("Nothing on screen reads “\(text)”", file: file, line: line) }
  }

  fileprivate func expectDisabled(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let target = try waitFor(identifier, file: file, line: line)
    guard !target.isEnabled else { throw FlowExpectationFailure("\(identifier) is enabled", file: file, line: line) }
  }

  fileprivate func expectEnabled(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let target = try waitFor(identifier, file: file, line: line)
    guard target.isEnabled else { throw FlowExpectationFailure("\(identifier) is disabled", file: file, line: line) }
  }

  fileprivate func expectNumber(in text: String, is expected: Int, file: StaticString = #filePath, line: UInt = #line) throws {
    guard Self.firstNumber(in: text) == expected else { throw FlowExpectationFailure("“\(text)” doesn't read \(expected)", file: file, line: line) }
  }

  /// The first whole number in the element's label moves by `delta` from what it read before.
  fileprivate func expectNumberChange(of identifier: String, from before: String, by delta: Int, file: StaticString = #filePath, line: UInt = #line) throws {
    guard let start = Self.firstNumber(in: before) else { throw FlowExpectationFailure("“\(before)” holds no number", file: file, line: line) }
    try waitFor(identifier, file: file, line: line)
    let deadline = Date().addingTimeInterval(10)
    var label = Self.text(of: element(identifier))
    while Date() < deadline, Self.firstNumber(in: label).map({ $0 - start }) != delta {
      Thread.sleep(forTimeInterval: 0.25)
      label = Self.text(of: element(identifier))
    }
    guard Self.firstNumber(in: label).map({ $0 - start }) == delta else {
      throw FlowExpectationFailure("\(identifier) went from “\(before)” to “\(label)”, not by \(delta)", file: file, line: line)
    }
  }

  /// The menu's toggle on iOS, and on every device the row's state, since a Mac menu item exposes no checkmark.
  fileprivate func expectEssential(_ category: String, _ essential: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    let toggle = try waitFor(MoneyAccessibilityID.categoryRowEssential(category), file: file, line: line)
    if device.kind != .mac, (toggle.isSelected || toggle.textValue == "1") != essential {
      throw FlowExpectationFailure("The Essential toggle of \(category) is not \(essential ? "on" : "off")", file: file, line: line)
    }
    let states = essential ? ["essential", "essential-by-default"] : ["not-essential"]
    try waitUntil("\(category) to be \(essential ? "essential" : "not essential")", file: file, line: line) {
      states.contains { self.exists(MoneyAccessibilityID.categoryRowEssentialState(category, $0)) }
    }
  }

  fileprivate func expectAbove(_ upper: String, _ lower: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let top = try waitFor(upper, file: file, line: line).frame.minY
    let bottom = try waitFor(lower, file: file, line: line).frame.minY
    guard top < bottom else { throw FlowExpectationFailure("\(upper) (\(top)) is not above \(lower) (\(bottom))", file: file, line: line) }
  }

  /// The history card sits below the expense's details, so the last detail row is revealed first.
  fileprivate func expectRefundLines(_ count: Int, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(MoneyAccessibilityID.expenseAmount, file: file, line: line)
    let refunds = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", MoneyRowPrefix.refundLine))
    try reveal(try identifier(of: refunds.firstMatch, described: "A refund in the edit history", file: file, line: line), file: file, line: line)
    guard refunds.count == count else {
      throw FlowExpectationFailure("The history holds \(refunds.count) refund lines, expected \(count)", file: file, line: line)
    }
  }

  fileprivate func expectSavingsMonths(file: StaticString = #filePath, line: UInt = #line) throws {
    let months = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", MoneyRowPrefix.savingsMonth))
    try reveal(try identifier(of: months.firstMatch, described: "A month's deposit", file: file, line: line), file: file, line: line)
  }

  /// The overview's expense rows load as they scroll in, so its expense card, and the count under the rows when there are any, are revealed first.
  fileprivate func expenseRow(named name: String, file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    try reveal(MoneyAccessibilityID.overviewExpensesHeading, file: file, line: line)
    if element(MoneyAccessibilityID.expensesCount).exists { try reveal(MoneyAccessibilityID.expensesCount, file: file, line: line) }
    return try row(named: name, prefix: MoneyRowPrefix.expense, file: file, line: line)
  }

  fileprivate func goalRow(named name: String, file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    try row(named: name, prefix: MoneyRowPrefix.goal, file: file, line: line)
  }

  fileprivate func presetRow(named name: String, file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    try row(named: name, prefix: MoneyRowPrefix.preset, file: file, line: line)
  }

  fileprivate func subscriptionRow(named name: String, file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    try row(named: name, prefix: MoneyRowPrefix.subscription, file: file, line: line)
  }

  /// A row reads `name` in its own label or, when its children aren't combined, in one of theirs.
  private func row(named name: String, prefix: String, file: StaticString, line: UInt) throws -> UUID {
    let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    let labelled = rows.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    let containing = rows.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    let deadline = Date().addingTimeInterval(FlowContext.defaultTimeout)
    while Date() < deadline {
      for candidate in [labelled, containing] where candidate.exists {
        guard let id = UUID(uuidString: String(candidate.identifier.dropFirst(prefix.count))) else { continue }
        return id
      }
      Thread.sleep(forTimeInterval: 0.25)
    }
    throw FlowExpectationFailure("No row under \(prefix) reads “\(name)”", file: file, line: line)
  }

  private func identifier(of element: XCUIElement, described description: String, file: StaticString, line: UInt) throws -> String {
    guard element.waitForExistence(timeout: FlowContext.defaultTimeout) else { throw FlowExpectationFailure("\(description) is not on screen", file: file, line: line) }
    return element.identifier
  }

  private static func month(_ text: String) -> Date? {
    try? Date(text, strategy: Date.ParseStrategy(format: "\(month: .wide) \(year: .defaultDigits)", locale: Locale(identifier: "en_US"), timeZone: .gmt))
  }

  /// A container such as a callout carries its identifier but no label of its own, so its text is its descendants' labels.
  private static func text(of element: XCUIElement) -> String {
    guard element.displayedText.isEmpty else { return plain(element.displayedText) }
    return element.descendants(matching: .any).allElementsBoundByIndex.map { plain($0.displayedText) }.filter { !$0.isEmpty }.joined(separator: " ")
  }

  private static func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
  }

  private static func firstNumber(in text: String) -> Int? {
    guard let match = text.firstMatch(of: /[0-9][0-9,]*/) else { return nil }
    return Int(match.0.replacingOccurrences(of: ",", with: ""))
  }

  private static func firstEuros(in text: String) -> Decimal? {
    guard let match = text.firstMatch(of: /€([0-9,]+\.[0-9]{2})/) else { return nil }
    return Decimal(string: match.1.replacingOccurrences(of: ",", with: ""))
  }
}
