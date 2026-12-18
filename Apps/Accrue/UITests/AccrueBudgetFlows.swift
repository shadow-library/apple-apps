import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueBudgetFlows: XCTestCase {
  @MainActor
  func testShouldStageLimitChanges() throws {
    try Flow(
      id: "accrue.budgets.limit-staging", title: "Raising Home's limit waits for next month, lowering applies at once", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Raise Home's limit", expected: "The form says the raise applies next month; this month's limit is unchanged.") { context in
          try context.openHomeBudget()
          try context.clearAndEnter("1800", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetFormLimitNoteStaged, contains: ["€1,500.00"])
        },
        Step("Save the raise", expected: "Home keeps this month's limit and shows the raise from next month.") { context in
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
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
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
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
      id: "accrue.budgets.limit-refused", title: "A second limit change in a month is refused", app: "Accrue", tags: ["money", "budgets"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .datePickerParts,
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
      id: "accrue.budgets.one-monthly-per-currency", title: "A second monthly budget in one currency is not offered", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Add a monthly budget in kroner", expected: "The monthly budget is saved.") { context in
          try context.open(.budgets)
          try context.tap(MoneyAccessibilityID.budgetsAdd)
          try context.tapSegment("Monthly", of: MoneyAccessibilityID.budgetFormKind)
          try context.waitFor(MoneyAccessibilityID.budgetFormCurrency)
          try context.enter("Kroner spending", into: MoneyAccessibilityID.budgetFormName)
          try context.enter("4000", into: MoneyAccessibilityID.budgetFormLimit)
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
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
      id: "accrue.budgets.pace", title: "A budget's pace moves from on track to at risk to over", app: "Accrue", tags: ["money", "budgets"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .datePickerParts,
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
      id: "accrue.budgets.consolidated", title: "The consolidated view adds budgets in euros, approximately, leaving pending rates out", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.everythingDefault, devices: .calendarDevices, coverageExemptions: .datePickerParts,
      steps: [
        Step("Turn on the consolidated view", expected: "It adds the budgets in euros, labelled approximate.") { context in
          try context.open(.overview)
          try context.flip(MoneyAccessibilityID.overviewConsolidatedToggle)
        } assertions: { context in
          consolidated.text = try context.labelText(of: MoneyAccessibilityID.overviewConsolidatedApproximate)
        },
        Step("Add a kroner expense whose day has a rate", expected: "The consolidated spending rises by its euro value, and the total in euros leaves nothing out.") { context in
          try context.addExpense(amount: "100", note: "Ferry", currency: "DKK")
          try context.flip(MoneyAccessibilityID.overviewSpentHomeToggle)
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewConsolidatedApproximate, from: consolidated.text, by: Decimal(string: "13.41") ?? 0)
          try context.waitForAbsence(MoneyAccessibilityID.overviewPendingNote, timeout: 2)
          consolidated.text = try context.labelText(of: MoneyAccessibilityID.overviewConsolidatedApproximate)
        },
        Step(
          "Add a kroner expense dated a day without a rate", expected: "Its rate is pending, so it doesn't count against what is left.",
          coverageExemptions: .systemCalendar
        ) { context in
          try context.addExpense(amount: "100", note: "Museum", currency: "DKK", on: (month: "June 2026", day: "June 14"))
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.overviewPendingNote)
          try context.expectChange(of: MoneyAccessibilityID.overviewConsolidatedApproximate, from: consolidated.text, by: 0)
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
      id: "accrue.budgets.subscription-override", title: "A subscription's budget override holds for its cycles", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.everythingDefault, coverageExemptions: .datePickerParts,
      steps: [
        Step("Add a kroner subscription counted in Home", expected: "The subscription is saved with its override.") { context in
          try context.open(.overview)
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
          krone.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(kroner))
          try context.open(.subscriptions)
          try context.tap(MoneyAccessibilityID.subscriptionsAdd)
          try context.enter("Streaming", into: MoneyAccessibilityID.subscriptionFormName)
          try context.enter("100", into: MoneyAccessibilityID.subscriptionFormAmount)
          try context.choose("DKK", in: MoneyAccessibilityID.subscriptionFormCurrency)
          try context.choose("Home · EUR", in: MoneyAccessibilityID.budgetChipPicker)
          try context.tap(MoneyAccessibilityID.subscriptionFormSave)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.subscriptionRow(try context.row(named: "Streaming", prefix: MoneyRowPrefix.subscription)))
        },
        Step("Confirm its cycle", expected: "The cycle's expense counts in Home, not in the kroner budget.") { context in
          try context.press(MoneyAccessibilityID.subscriptionRowConfirm(try context.row(named: "Streaming", prefix: MoneyRowPrefix.subscription)))
          try context.waitFor(MoneyAccessibilityID.subscriptionsNotice)
          try context.open(.overview)
        } assertions: { context in
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), from: home.text, by: Decimal(string: "13.41") ?? 0)
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(kroner), contains: [krone.text])
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["€13.41"])
          home.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.home))
        },
        Step("Delete the subscription", expected: "The subscription's cost goes; the cycle's expense still counts in Home.") { context in
          try context.open(.subscriptions)
          try context.press(MoneyAccessibilityID.subscriptionRow(try context.row(named: "Streaming", prefix: MoneyRowPrefix.subscription)))
          try context.press(MoneyAccessibilityID.subscriptionFormDelete)
          try context.tap(MoneyAccessibilityID.subscriptionFormDeleteConfirm)
          try context.waitForAbsence(MoneyAccessibilityID.subscriptionFormDelete)
          try context.open(.overview)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["€0.00"])
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), contains: [home.text])
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(kroner), contains: [krone.text])
        },
      ]
    ).run(in: self)
  }
}
