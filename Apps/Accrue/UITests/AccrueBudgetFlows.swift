import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueBudgetFlows: XCTestCase {
  @MainActor
  func testShouldStageLimitChanges() throws {
    try Flow(
      id: "accrue.budgets.limit-staging", title: "Raising the limit waits for next month, lowering applies at once", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .datePickerParts,
      steps: [
        Step("Raise the limit", expected: "The form says the raise applies next month; this month's limit is unchanged.") { context in
          try context.openMainBudget()
          try context.clearAndEnter("1800", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetFormLimitNoteStaged, contains: ["€1,500.00"])
        },
        Step("Save the raise", expected: "The budget keeps this month's limit and shows the raise from next month.") { context in
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
          try context.waitFor(MoneyAccessibilityID.budgetsAdd)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.main), contains: ["€1,500.00", "€1,800.00"])
        },
        Step("Lower the limit", expected: "Lowering applies at once and the pending raise is dropped.") { context in
          try context.openMainBudget()
          try context.clearAndEnter("1400", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetFormLimitNoteAppliedDropping, contains: ["€1,800.00"])
        },
        Step("Save the lowering", expected: "The budget shows the lower limit and no pending raise.") { context in
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
          try context.waitFor(MoneyAccessibilityID.budgetsAdd)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.main), contains: ["€1,400.00"], excludes: ["€1,800.00"])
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
        Step("Lower the limit", expected: "Lowering applies at once.") { context in
          try context.openMainBudget()
          try context.clearAndEnter("1400", into: MoneyAccessibilityID.budgetFormLimit)
          try context.saveBudgetForm()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.main), contains: ["€1,400.00"])
        },
        Step("Raise it above where the month began", expected: "The change is refused: this month's limit has already changed, raise it again next month.") { context in
          try context.openMainBudget()
          try context.clearAndEnter("1800", into: MoneyAccessibilityID.budgetFormLimit)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.budgetFormLimitNoteRefused)
          try context.expectDisabled(MoneyAccessibilityID.budgetFormSave)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAllowOneMonthlyBudgetPerCurrency() throws {
    try Flow(
      id: "accrue.budgets.one-monthly-per-currency", title: "A currency has one monthly budget, which an expense can choose over a trip", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.moneyHistory, coverageExemptions: .menuButtons,
      steps: [
        Step("Add a monthly budget in kroner", expected: "The monthly budget is saved.") { context in
          try context.openNewMonthlyBudget()
          try context.choose("DKK", in: MoneyAccessibilityID.budgetFormCurrency)
          try context.enter("Kroner spending", into: MoneyAccessibilityID.budgetFormName)
          try context.enter("4000", into: MoneyAccessibilityID.budgetFormLimit)
          try context.saveBudgetForm()
        } assertions: { context in
          try context.expectText("Kroner spending")
        },
        Step("Spend kroner outside the trip", expected: "The trip covers today, so the expense chooses between it and the monthly budget.") { context in
          try context.openExpenseForm()
          try context.enter("100", into: MoneyAccessibilityID.expenseFormAmount)
          try context.choose("DKK", in: MoneyAccessibilityID.expenseFormCurrency)
          try context.reveal(MoneyAccessibilityID.budgetChipReasonTrip)
          try context.choose("Kroner spending", in: MoneyAccessibilityID.budgetChipPicker)
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.budgetChipReasonChosen)
        },
        Step("Save it", expected: "The monthly budget counts it.") { context in
          try context.saveExpenseForm()
          try context.open(.budgets)
        } assertions: { context in
          try context.expectLabel(
            MoneyAccessibilityID.budgetRow(try context.row(named: "Kroner spending", prefix: MoneyRowPrefix.budget)), contains: ["DKK 100.00", "DKK 4,000.00"])
        },
        Step("Try a second one in kroner", expected: "Kroner are no longer offered for a monthly budget.") { context in
          try context.openNewMonthlyBudget()
          try context.press(MoneyAccessibilityID.budgetFormCurrency)
        } assertions: { context in
          try context.expectOption("USD", in: MoneyAccessibilityID.budgetFormCurrency, offered: true)
          try context.expectOption("DKK", in: MoneyAccessibilityID.budgetFormCurrency, offered: false)
          try context.pick("USD", in: MoneyAccessibilityID.budgetFormCurrency)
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
        Step("Spend part of the limit", expected: "The budget is on track, with what is safe to spend a day.") { context in
          try context.addExpense(amount: "600", note: "Furniture")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), contains: ["On track", "a day to stay within"])
        },
        Step("Spend to 80 percent", expected: "The budget is at risk.") { context in
          try context.addExpense(amount: "600", note: "Laptop")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), contains: ["At risk"])
        },
        Step("Spend past the limit", expected: "The budget is over.") { context in
          try context.addExpense(amount: "400", note: "Bike")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), contains: ["Over by €100.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldShowOneCurrencyAtATime() throws {
    try Flow(
      id: "accrue.budgets.currencies", title: "Overview shows one currency at a time and never adds two up", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Spend in euros and in kroner", expected: "Both are saved, each as typed.") { context in
          try context.addExpense(amount: "20", note: "Lunch", currency: "EUR")
          try context.addExpense(amount: "100", note: "Ferry", currency: "DKK")
        },
        Step("Show kroner", expected: "The total and the expenses are the kroner ones.") { context in
          try context.tapSegment("DKK", of: MoneyAccessibilityID.overviewCurrency)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSpentTotal("DKK"), contains: ["DKK 100.00"])
          _ = try context.expenseRow(named: "Ferry")
        },
        Step("Show euros", expected: "The total is the euro one, without the kroner.") { context in
          try context.open(.overview)
          try context.tapSegment("EUR", of: MoneyAccessibilityID.overviewCurrency)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSpentTotal("EUR"), contains: ["€20.00"])
          _ = try context.expenseRow(named: "Lunch")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAddACurrencyWithABudget() throws {
    try Flow(
      id: "accrue.budgets.new-currency", title: "A budget in a new currency lets expenses be logged in it", app: "Accrue", tags: ["money", "budgets"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Add a dollar budget without a name or a limit", expected: "It is saved and goes by its currency.") { context in
          try context.openNewMonthlyBudget()
          try context.choose("USD", in: MoneyAccessibilityID.budgetFormCurrency)
          try context.saveBudgetForm()
        } assertions: { context in
          try context.expectText("US Dollar")
        },
        Step("Spend in dollars", expected: "Overview totals dollars on their own.") { context in
          try context.addExpense(amount: "12", note: "Domain", currency: "USD")
          try context.tapSegment("USD", of: MoneyAccessibilityID.overviewCurrency)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSpentTotal("USD"), contains: ["$12.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCountASubscriptionCycleInItsBudget() throws {
    let kroner = ScenarioRecord.id(.budget, "everything-default", "kroner")
    let euros = Captured()
    try Flow(
      id: "accrue.budgets.subscription", title: "A subscription's cycles count in its currency's budget", app: "Accrue",
      tags: ["money", "budgets"], launch: AccrueLaunch.everythingDefault, coverageExemptions: .datePickerParts,
      steps: [
        Step("Add a kroner subscription", expected: "The subscription is saved.") { context in
          try context.open(.overview)
          euros.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main))
          try context.open(.subscriptions)
          try context.tap(MoneyAccessibilityID.subscriptionsAdd)
          try context.enter("Streaming", into: MoneyAccessibilityID.subscriptionFormName)
          try context.enter("100", into: MoneyAccessibilityID.subscriptionFormAmount)
          try context.choose("DKK", in: MoneyAccessibilityID.subscriptionFormCurrency)
          try context.tap(MoneyAccessibilityID.subscriptionFormSave)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.subscriptionRow(try context.row(named: "Streaming", prefix: MoneyRowPrefix.subscription)))
        },
        Step("Confirm its cycle", expected: "The cycle's expense counts in the kroner budget, not in the euro one.") { context in
          try context.press(MoneyAccessibilityID.subscriptionRowConfirm(try context.row(named: "Streaming", prefix: MoneyRowPrefix.subscription)))
          try context.waitFor(MoneyAccessibilityID.subscriptionsNotice)
          try context.open(.overview)
          try context.tapSegment("DKK", of: MoneyAccessibilityID.overviewCurrency)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(kroner), contains: ["DKK 100.00"])
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), contains: [euros.text])
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["DKK 100.00"])
        },
        Step("Delete the subscription", expected: "The subscription's cost goes; the cycle's expense still counts.") { context in
          try context.open(.subscriptions)
          try context.press(MoneyAccessibilityID.subscriptionRow(try context.row(named: "Streaming", prefix: MoneyRowPrefix.subscription)))
          try context.press(MoneyAccessibilityID.subscriptionFormDelete)
          try context.tap(MoneyAccessibilityID.subscriptionFormDeleteConfirm)
          try context.waitForAbsence(MoneyAccessibilityID.subscriptionFormDelete)
          try context.open(.overview)
          try context.tapSegment("DKK", of: MoneyAccessibilityID.overviewCurrency)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["DKK 0.00"])
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(kroner), contains: ["DKK 100.00"])
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  fileprivate func openNewMonthlyBudget(file: StaticString = #filePath, line: UInt = #line) throws {
    try open(.budgets, file: file, line: line)
    try tap(MoneyAccessibilityID.budgetsAdd, file: file, line: line)
    try tapSegment("Monthly", of: MoneyAccessibilityID.budgetFormKind, file: file, line: line)
    try waitFor(MoneyAccessibilityID.budgetFormCurrency, file: file, line: line)
  }

  fileprivate func saveBudgetForm(file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(MoneyAccessibilityID.budgetFormSave, file: file, line: line)
    try waitForAbsence(MoneyAccessibilityID.budgetFormSave, file: file, line: line)
    try waitFor(MoneyAccessibilityID.budgetsAdd, file: file, line: line)
  }
}
