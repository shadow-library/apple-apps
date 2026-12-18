import ShadowUITesting
import XCTest

nonisolated final class AccrueOnboardingFlows: XCTestCase {
  @MainActor
  func testShouldSetUpWithALimit() throws {
    try Flow(
      id: "accrue.onboarding.with-limit", title: "Setting up with a second currency and a monthly limit", app: "Accrue", tags: ["onboarding", "money"],
      launch: AccrueLaunch.fresh,
      steps: [
        Step("Start", expected: "The first step offers the home currency, other currencies and the time zone.") { context in
          try context.startSetup()
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.basicsTimeZone, because: "the time zone decides which day an expense falls on")
          try context.requireAbsent(OnboardingAccessibilityID.budgetLimit, because: "the limit is the next step")
        },
        Step("Turn on another currency", expected: "The list leaves the home currency out, and euros turn on.") { context in
          try context.press(OnboardingAccessibilityID.basicsOtherCurrencies)
          try context.flip(OnboardingAccessibilityID.currencyOther("EUR"))
        } assertions: { context in
          try context.requireValue(OnboardingAccessibilityID.currencyOther("EUR"), "1", because: "euros were turned on")
          try context.requireAbsent(OnboardingAccessibilityID.currencyOther("USD"), because: "US dollars are the home currency under the pinned en_US locale")
        },
        Step("Enter a limit of zero", expected: "Zero is refused, and the step stays.") { context in
          try context.goBack()
          try context.continueSetup(to: OnboardingAccessibilityID.budgetLimit)
          try context.enter("0", into: OnboardingAccessibilityID.budgetLimit)
          try context.dismissOnboardingKeyboard()
          try context.press(OnboardingAccessibilityID.footerContinue)
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.budgetProblem, because: "a limit is above zero or left empty")
          try context.requireAbsent(OnboardingAccessibilityID.footerCreate, because: "a refused limit goes no further")
        },
        Step("Enter 1,500", expected: "The last step sums up both currencies and the limit.") { context in
          try context.clearAndEnter("1500", into: OnboardingAccessibilityID.budgetLimit)
          try context.continueSetup(to: OnboardingAccessibilityID.footerCreate)
        } assertions: { context in
          try context.expectLabel(OnboardingAccessibilityID.readyHomeCurrency, contains: ["USD"])
          try context.expectLabel(OnboardingAccessibilityID.readyOtherCurrencies, contains: ["EUR"])
          try context.expectLabel(OnboardingAccessibilityID.readyHomeBudget, contains: ["$1,500.00"])
        },
        Step("Create", expected: "Overview opens with Home's limit, and Settings keeps both currencies.") { context in
          try context.finishSetup()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), contains: ["$1,500.00"])
          try context.open(.settings)
          try context.requireValue(SettingsAccessibilityID.moneyCurrencies, containing: "USD, EUR", because: "both currencies were chosen while setting up")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSetUpWithoutALimit() throws {
    try Flow(
      id: "accrue.onboarding.no-limit", title: "Setting up without a monthly limit", app: "Accrue", tags: ["onboarding", "money"], launch: AccrueLaunch.fresh,
      steps: [
        Step("Walk every step, leaving the limit empty", expected: "The last step comes without a limit or other currencies.") { context in
          try context.startSetup()
          try context.continueSetup(to: OnboardingAccessibilityID.budgetLimit)
          try context.continueSetup(to: OnboardingAccessibilityID.footerCreate)
        } assertions: { context in
          try context.expectLabel(OnboardingAccessibilityID.readyHomeCurrency, contains: ["USD"])
          try context.expectLabel(OnboardingAccessibilityID.readyHomeBudget, contains: [], excludes: ["$"])
          try context.requireAbsent(OnboardingAccessibilityID.readyOtherCurrencies, because: "only the home currency is on")
        },
        Step("Create", expected: "Overview lists Home with no limit.") { context in
          try context.finishSetup()
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewBudget(ScenarioRecord.home), contains: ["No limit set"])
        },
        Step("Give Home a limit", expected: "The limit applies this month.") { context in
          try context.openHomeBudget()
          try context.enter("900", into: MoneyAccessibilityID.budgetFormLimit)
          try context.requireAbsent(MoneyAccessibilityID.budgetFormLimitNoteStaged, because: "a first limit waits for no month")
          try context.tap(MoneyAccessibilityID.budgetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.budgetFormSave)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.home), contains: ["$900.00"])
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  fileprivate func startSetup(file: StaticString = #filePath, line: UInt = #line) throws {
    try press(OnboardingAccessibilityID.welcomeStart, file: file, line: line)
    try waitFor(OnboardingAccessibilityID.basicsHomeCurrency, file: file, line: line)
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
      element(OnboardingAccessibilityID.headerTitle).swipeDown()
    #endif
    guard app.keyboards.firstMatch.waitForNonExistence(timeout: 5) else { throw FlowExpectationFailure("The keyboard stayed up", file: file, line: line) }
  }
}
