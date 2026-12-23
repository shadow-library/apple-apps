import ShadowUITesting
import XCTest

nonisolated final class AccrueOnboardingFlows: XCTestCase {
  @MainActor
  func testShouldSetUpWithALimit() throws {
    try Flow(
      id: "accrue.onboarding.with-limit", title: "Setting up with a currency and a monthly limit", app: "Accrue", tags: ["onboarding", "money"],
      launch: AccrueLaunch.fresh,
      steps: [
        Step("Start", expected: "The first step is about sync alone, with a way on without it.") { context in
          try context.press(OnboardingAccessibilityID.welcomeStart)
        } assertions: { context in
          try context.waitFor(OnboardingAccessibilityID.syncSetUp)
          try context.requirePresent(OnboardingAccessibilityID.footerContinue, because: "sync is optional")
          try context.requireAbsent(OnboardingAccessibilityID.basicsCurrency, because: "the first budget is the next step")
          try context.requireAbsent(OnboardingAccessibilityID.syncOn, because: "sync is off on a new device")
        },
        Step("Continue without sync", expected: "The next step asks for the budget's currency alone.") { context in
          try context.continueSetup(to: OnboardingAccessibilityID.basicsCurrency)
        } assertions: { context in
          try context.requireAbsent(OnboardingAccessibilityID.budgetLimit, because: "the limit is the next step")
          try context.requireAbsent(OnboardingAccessibilityID.syncSetUp, because: "sync has its own step")
        },
        Step("Choose euros", expected: "The first budget is in euros rather than the region's dollars.") { context in
          try context.choose("Euro", in: OnboardingAccessibilityID.basicsCurrency)
        },
        Step("Enter a limit of zero", expected: "Zero is refused, and the step stays.") { context in
          try context.continueSetup(to: OnboardingAccessibilityID.budgetLimit)
          try context.enter("0", into: OnboardingAccessibilityID.budgetLimit)
          try context.dismissOnboardingKeyboard()
          try context.press(OnboardingAccessibilityID.footerContinue)
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.budgetProblem, because: "a limit is above zero or left empty")
          try context.requireAbsent(OnboardingAccessibilityID.footerCreate, because: "a refused limit goes no further")
        },
        Step("Enter 1,500", expected: "The last step sums up the currency and the limit.") { context in
          try context.clearAndEnter("1500", into: OnboardingAccessibilityID.budgetLimit)
          try context.continueSetup(to: OnboardingAccessibilityID.footerCreate)
        } assertions: { context in
          try context.expectLabel(OnboardingAccessibilityID.readyCurrency, contains: ["EUR"])
          try context.expectLabel(OnboardingAccessibilityID.readyBudget, contains: ["€1,500.00"])
        },
        Step("Create", expected: "Overview opens with the euro budget and its limit.") { context in
          try context.finishSetup()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), contains: ["€1,500.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSetUpWithoutALimit() throws {
    try Flow(
      id: "accrue.onboarding.no-limit", title: "Setting up without a monthly limit", app: "Accrue", tags: ["onboarding", "money"], launch: AccrueLaunch.fresh,
      steps: [
        Step("Walk every step, leaving the limit empty", expected: "The last step comes without a limit.") { context in
          try context.startSetup()
          try context.continueSetup(to: OnboardingAccessibilityID.budgetLimit)
          try context.continueSetup(to: OnboardingAccessibilityID.footerCreate)
        } assertions: { context in
          try context.expectLabel(OnboardingAccessibilityID.readyCurrency, contains: ["USD"])
          try context.expectLabel(OnboardingAccessibilityID.readyBudget, contains: [], excludes: ["$"])
        },
        Step("Create", expected: "Overview lists the budget with no limit.") { context in
          try context.finishSetup()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.dollars), contains: ["No limit set"])
        },
        Step("Give the budget a limit", expected: "The limit applies this month.") { context in
          try context.openBudget(ScenarioRecord.dollars)
          try context.enter("900", into: MoneyAccessibilityID.budgetFormLimit)
          try context.requireAbsent(MoneyAccessibilityID.budgetFormLimitNoteStaged, because: "a first limit waits for no month")
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.dollars), contains: ["$900.00"])
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  fileprivate func startSetup(file: StaticString = #filePath, line: UInt = #line) throws {
    try press(OnboardingAccessibilityID.welcomeStart, file: file, line: line)
    try waitFor(OnboardingAccessibilityID.syncSetUp, file: file, line: line)
    try continueSetup(to: OnboardingAccessibilityID.basicsCurrency, file: file, line: line)
  }

  fileprivate func continueSetup(to marker: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try dismissOnboardingKeyboard(file: file, line: line)
    try press(OnboardingAccessibilityID.footerContinue, file: file, line: line)
    try waitFor(marker, file: file, line: line)
  }

  fileprivate func finishSetup(file: StaticString = #filePath, line: UInt = #line) throws {
    try press(OnboardingAccessibilityID.footerCreate, file: file, line: line)
    try waitForAbsence(OnboardingAccessibilityID.footerCreate, file: file, line: line)
    try waitFor(AccrueScreen.overview.anchor, file: file, line: line)
  }

  /// The limit's decimal pad has no return key.
  fileprivate func dismissOnboardingKeyboard(file: StaticString = #filePath, line: UInt = #line) throws {
    guard app.keyboards.firstMatch.exists else { return }
    #if os(iOS)
      app.scrollViews.firstMatch.swipeDown()
    #endif
    guard app.keyboards.firstMatch.waitForNonExistence(timeout: 5) else { throw FlowExpectationFailure("The keyboard stayed up", file: file, line: line) }
  }
}
