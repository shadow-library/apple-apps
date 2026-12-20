import ShadowUITesting
import XCTest

nonisolated final class AccrueSmokeFlows: XCTestCase {
  @MainActor
  func testShouldLaunch() throws {
    let welcome = OnboardingAccessibilityID.welcomeTitle
    let overview = AccrueScreen.overview.anchor
    try Flow(
      id: "accrue.smoke.launch", title: "Shadow Accrue launches", app: "Accrue", tags: ["smoke"],
      steps: [
        Step("Launch", expected: "The app opens on its welcome for an empty vault or a device it has not welcomed, or on Overview, never on both or on neither.", audit: .skip) {
          context in
          try context.waitUntil("the welcome or Overview", timeout: 60) { context.exists(welcome) || context.exists(overview) }
        } assertions: { context in
          XCTAssertNotEqual(context.exists(welcome), context.exists(overview), "exactly one of the two first screens is showing")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldReachEverySection() throws {
    try Flow(
      id: "accrue.smoke.sections", title: "Every section opens on its own data", app: "Accrue", tags: ["smoke"], launch: AccrueLaunch.moneyHistory,
      coverageExemptions: .menuButtons,
      steps: [
        Step("Open Overview", expected: "Overview shows June's spending so far, one currency at a time.") { context in
          try context.open(.overview)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSpentTotal("EUR"), contains: ["€537.50"])
          try context.tapSegment("DKK", of: MoneyAccessibilityID.overviewCurrency)
          try context.expectLabel(MoneyAccessibilityID.overviewSpentTotal("DKK"), contains: ["DKK 522.00"])
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["DKK 0.00", "0 active"], excludes: ["Music"])
        },
        Step("Open Expenses", expected: "Every expense since January is counted, not only June's.") { context in
          try context.open(.expenses)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.expensesSummary, contains: ["€5,627.50", "DKK 522.00"])
        },
        Step("Open Budgets", expected: "The monthly budget and the trip are listed.") { context in
          try context.open(.budgets)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.main), contains: ["€1,500.00"])
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.id(.budget, "money-history", "trip")), contains: ["Copenhagen weekend"])
        },
        Step("Open Subscriptions", expected: "The subscriptions are listed with their price.") { context in
          try context.open(.subscriptions)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.subscriptionRow(ScenarioRecord.id(.subscription, "money-history", "music")), contains: ["Music streaming", "€10.99"])
        },
        Step("Open Savings", expected: "The balance shows.") { context in
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.savingsStanding, contains: ["€584.00"])
        },
        Step("Open Categories, Presets, Ask and Settings", expected: "Each opens from where its device lists it.") { context in
          try context.open(.categories)
          try context.open(.presets)
          try context.open(.ask)
          try context.open(.settings)
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.moneyTimeZone, containing: "Berlin", because: "the account keeps its days in Berlin")
        },
      ]
    ).run(in: self)
  }
}
