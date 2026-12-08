import ShadowUITesting
import XCTest

nonisolated final class MemoirPurposeFlows: XCTestCase {
  private static let fresh = UITestLaunch(scenario: "fresh")

  private static var moneyOnly: Flow {
    Flow(
      id: "memoir.onboarding.money-only", title: "Spending-only purpose", app: "Memoir", checklist: ["12.1"], tags: ["onboarding"], launch: fresh,
      steps: [
        Step("Choose spending only", expected: "The spending-only purpose is selected on the first step.") { context in
          try context.startSetup()
          try context.press(OnboardingAccessibilityID.purposePreset("spending"))
          try context.requireSelected(OnboardingAccessibilityID.purposePreset("spending"))
        },
        Step("Walk to the currency", expected: "The steps are home currency, Home's limit, ready; there is no day or quest step.") { context in
          try context.continueOnboarding(to: .currency)
          try context.requireOnboardingAbsent(.day, .quest, .schedule, .strictness)
        },
        Step("Turn on another currency", expected: "The currency list offers the others, the base currency left out, and euros turn on.") { context in
          try context.press(OnboardingAccessibilityID.currencyOthers)
          try context.requireAbsent(OnboardingAccessibilityID.currencyOther("USD"), because: "US dollars are the base currency under the pinned en_US locale")
          try context.flip(OnboardingAccessibilityID.currencyOther("EUR"))
          try context.requireValue(OnboardingAccessibilityID.currencyOther("EUR"), "1", because: "euros were turned on")
          try context.goBack()
          try context.waitFor(MemoirOnboardingStep.currency.marker)
          try context.continueOnboarding(to: .budget)
        },
        Step("Enter Home's limit", expected: "Home's limit is accepted and Ready follows.") { context in
          try context.type("1500", into: OnboardingAccessibilityID.budgetLimit)
          try context.continueOnboarding(to: .ready)
        },
        Step("Create", expected: "Ready finishes with Money and Reflect as the tabs; Settings is in Money's toolbar.") { context in
          try context.finishOnboarding()
          try context.waitFor(MoneyAccessibilityID.overviewAddExpense)
        } assertions: { context in
          switch context.device.kind {
          case .phone:
            for tab in ["money", "reflect"] { try context.requirePresent(NavigationAccessibilityID.tab(tab), because: "\(tab) shows") }
            for tab in ["today", "plan", "hero"] { try context.requireAbsent(NavigationAccessibilityID.tab(tab), because: "\(tab) is off") }
            try context.requirePresent(NavigationAccessibilityID.toolbarLink("settings"), because: "Settings is in Money's toolbar")
          case .pad, .mac:
            try context.requirePresent(NavigationAccessibilityID.sidebarRow("money"), because: "Money is listed")
            try context.requireAbsent(NavigationAccessibilityID.sidebarRow("today"), because: "Today is off")
          }
        },
      ])
  }

  private static var habitsOnly: Flow {
    Flow(
      id: "memoir.onboarding.habits-only", title: "Habits-only purpose", app: "Memoir", checklist: ["12.2"], tags: ["onboarding"], launch: fresh,
      steps: [
        Step("Choose habits only", expected: "The habits-only purpose is selected.") { context in
          try context.startSetup()
          try context.press(OnboardingAccessibilityID.purposePreset("habits"))
          try context.requireSelected(OnboardingAccessibilityID.purposePreset("habits"))
        },
        Step("Walk day, currency and the quest's three steps", expected: "The steps are day, home currency, the quest's three steps, ready; no limit step.") { context in
          try context.continueOnboarding(to: .day)
          try context.continueOnboarding(to: .currency)
          try context.requireAbsent(OnboardingAccessibilityID.currencyOthers, because: "other currencies are offered only with Money")
          try context.continueOnboarding(to: .quest)
          try context.enterQuestName("Walk")
          try context.continueOnboarding(to: .strictness)
          try context.continueOnboarding(to: .ready)
          try context.requireOnboardingAbsent(.budget)
        },
        Step("Create", expected: "Today, Plan, Reflect, Hero show; Money does not.") { context in
          try context.finishOnboarding()
        } assertions: { context in
          switch context.device.kind {
          case .phone:
            for tab in ["today", "plan", "reflect", "hero"] { try context.requirePresent(NavigationAccessibilityID.tab(tab), because: "\(tab) shows") }
            try context.requireAbsent(NavigationAccessibilityID.tab("money"), because: "Money is off")
          case .pad, .mac:
            for row in ["today", "planningBoard", "hero"] { try context.requirePresent(NavigationAccessibilityID.sidebarRow(row), because: "\(row) shows") }
            try context.requireAbsent(NavigationAccessibilityID.sidebarRow("money"), because: "Money is off")
          }
        },
      ])
  }

  private static var everything: Flow {
    Flow(
      id: "memoir.onboarding.everything-no-limit", title: "Everything, no limit", app: "Memoir", checklist: ["12.3"], tags: ["onboarding"], launch: fresh,
      steps: [
        Step("Choose everything", expected: "The everything purpose is selected.") { context in
          try context.startSetup()
          try context.press(OnboardingAccessibilityID.purposePreset("everything"))
          try context.requireSelected(OnboardingAccessibilityID.purposePreset("everything"))
        },
        Step("Walk every step leaving the limit empty", expected: "Ready finishes with Home's limit left empty.") { context in
          try context.continueOnboarding(to: .day)
          try context.continueOnboarding(to: .currency)
          try context.continueOnboarding(to: .quest)
          try context.enterQuestName("Walk")
          try context.continueOnboarding(to: .strictness)
          try context.continueOnboarding(to: .budget)
          try context.continueOnboarding(to: .ready)
          try context.finishOnboarding()
        },
        Step("Open Money", expected: "Money shows Home with no limit and asks for one.") { context in
          try context.openDestination(tab: "money", destination: "money")
          try context.waitFor(MoneyAccessibilityID.overviewBudgetsSummary)
        } assertions: { context in
          let rows = context.identifierPrefix(of: MoneyAccessibilityID.overviewBudget(UUID()))
          try context.waitUntil("Home's budget row to say no limit is set") {
            context.identifiers(withPrefix: rows).contains { $0.displayedText.localizedCaseInsensitiveContains("No limit set") }
          }
        },
      ])
  }

  private static var custom: Flow {
    @MainActor func problem(_ context: FlowContext, reason: String) throws {
      try context.press(OnboardingAccessibilityID.footerContinue)
      try context.requirePresent(OnboardingAccessibilityID.purposeProblem(reason), because: "the choice is refused")
      try context.requireAbsent(MemoirOnboardingStep.currency.marker, because: "a refused choice stays on the first step")
    }
    @MainActor func set(_ context: FlowContext, _ module: MemoirModuleKey, _ on: Bool) throws {
      let id = OnboardingAccessibilityID.purposeModule(module.rawValue)
      try context.waitFor(id)
      if context.element(id).textValue == (on ? "1" : "0") { return }
      try context.flip(id)
      try context.requireValue(id, on ? "1" : "0", because: "\(module.rawValue) was turned \(on ? "on" : "off")")
    }
    return Flow(
      id: "memoir.onboarding.custom-modules", title: "Custom modules", app: "Memoir", checklist: ["12.4"], tags: ["onboarding"], launch: fresh,
      steps: [
        Step("Choose for myself", expected: "Every module is offered.") { context in
          try context.startSetup()
          try context.press(OnboardingAccessibilityID.purposeCustom)
          for module in MemoirModuleKey.allCases { try context.waitFor(OnboardingAccessibilityID.purposeModule(module.rawValue)) }
        },
        Step("Journal alone", expected: "Journal alone is accepted.", audit: .skip) { context in
          for module in MemoirModuleKey.allCases where module != .journal { try set(context, module, false) }
          try context.continueOnboarding(to: .currency)
          try context.press(OnboardingAccessibilityID.footerBack)
          try context.waitFor(OnboardingAccessibilityID.purposeModule(MemoirModuleKey.journal.rawValue))
        },
        Step("Hero alone", expected: "Hero alone is refused inline with the reason.", audit: .skip) { context in
          try set(context, .hero, true)
          try set(context, .journal, false)
          try problem(context, reason: "hero-needs-quests-or-money")
        },
        Step("Quests without Hero", expected: "Quests without Hero is refused inline with the reason.", audit: .skip) { context in
          try set(context, .quests, true)
          try set(context, .hero, false)
          try problem(context, reason: "quests-need-hero")
        },
        Step("Nothing chosen", expected: "An empty choice is refused.", audit: .skip) { context in
          try set(context, .quests, false)
          try problem(context, reason: "empty")
        },
      ])
  }

  @MainActor func testShouldOnboardForMoneyOnly() throws { try Self.moneyOnly.run(in: self) }
  @MainActor func testShouldOnboardForHabitsOnly() throws { try Self.habitsOnly.run(in: self) }
  @MainActor func testShouldOnboardForEverythingWithoutALimit() throws { try Self.everything.run(in: self) }
  @MainActor func testShouldRefuseInvalidCustomModules() throws { try Self.custom.run(in: self) }
}

nonisolated final class MemoirFeatureFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")
  private static let settingsParts: [CoverageExemption] = [.descendants(of: .datePicker)] + macSettingsTabs
  #if os(macOS)
    /// The Settings window's toolbar tabs, to which SwiftUI applies no `Tab` identifier.
    private static let macSettingsTabs: [CoverageExemption] = [.label("Features"), .label("AI Settings"), .label("Sync"), .label("About Memoir")]
  #else
    private static let macSettingsTabs: [CoverageExemption] = []
  #endif

  private static var meals: Flow {
    Flow(
      id: "memoir.features.meals-toggle", title: "Meals off and on", app: "Memoir", checklist: ["12.5"], tags: ["features"], launch: everything,
      coverageExemptions: settingsParts,
      steps: [
        Step("Open Features", expected: "Every module is on.") { context in
          try context.openFeatures()
        } assertions: { context in
          for module in MemoirModuleKey.allCases {
            try context.requireValue(SettingsAccessibilityID.featuresToggle(module.rawValue), "1", because: "\(module.rawValue) starts on")
          }
        },
        Step("Log a meal", expected: "A meal is logged while Meals is on.") { context in
          try context.logMeal(named: "Oats")
        },
        Step("Check Meals is listed", expected: "Meals is in Reflect's logs and History.") { context in
          try Self.requireMeals(context, listed: true)
        },
        Step("Turn Meals off", expected: "Meals leaves Reflect's logs and History.", audit: .skip) { context in
          try context.setModule(.meals, on: false)
        } assertions: { context in
          try Self.requireMeals(context, listed: false)
        },
        Step("Turn Meals on", expected: "Meals returns with its data intact.", audit: .skip) { context in
          try context.setModule(.meals, on: true)
        } assertions: { context in
          try Self.requireMeals(context, listed: true)
          try context.openLogEntry("meals")
          try context.waitUntil("the meal logged before to be back") { context.hasIdentifier(withPrefix: LogAccessibilityID.meal("")) }
        },
      ])
  }

  @MainActor
  private static func requireMeals(_ context: FlowContext, listed: Bool) throws {
    try context.requireLogEntries(present: listed ? ["journal", "meals"] : ["journal"], absent: listed ? [] : ["meals"])
    try context.requireHistoryFilter("meal", present: listed)
  }

  @MainActor
  private static func requireQuestTabs(_ context: FlowContext, present: Bool) throws {
    for (tab, destination) in [("today", "today"), ("plan", "planningBoard")] {
      let id = context.tabOrSidebar(tab, destination: destination)
      if present { try context.requirePresent(id, because: "Quests are on") } else { try context.requireAbsent(id, because: "Quests are off") }
    }
  }

  private static var questsOff: Flow {
    Flow(
      id: "memoir.features.quests-off", title: "Quests off pauses quests", app: "Memoir", checklist: ["12.6"], tags: ["features"], launch: everything,
      coverageExemptions: settingsParts,
      steps: [
        Step("Turn Quests off", expected: "The confirmation says how many quests will pause.") { context in
          try Self.requireQuestTabs(context, present: true)
          try context.openFeatures()
          if context.device.kind == .phone {
            try context.tap(NavigationAccessibilityID.tab("money"))
            try context.press(MoneyAccessibilityID.overviewBudgetsManage)
            try context.waitFor(MoneyAccessibilityID.budgetsAdd)
            try context.tap(NavigationAccessibilityID.tab("today"))
          }
          try context.flip(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.quests.rawValue))
          try context.requirePresent(SettingsAccessibilityID.featuresPauseConfirm, because: "turning Quests off asks")
        } assertions: { context in
          let pattern = "Pause [0-9]+ quests?\\?"
          let title = context.app.staticTexts.matching(NSPredicate(format: "label MATCHES %@ OR value MATCHES %@", pattern, pattern)).firstMatch
          XCTAssertTrue(title.waitForExistence(timeout: 5), "the confirmation names how many quests will pause")
        },
        Step("Confirm", expected: "Today and Plan disappear.", audit: .skip) { context in
          try context.press(SettingsAccessibilityID.featuresPauseConfirm)
          try context.reopenFeatures()
          try context.requireValue(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.quests.rawValue), "0", because: "Quests were paused")
        } assertions: { context in
          try Self.requireQuestTabs(context, present: false)
        },
        Step(
          "Turn Quests on", expected: "The quests are inactive in history and none is reactivated.", coverageExemptions: [.label("Today"), .label("Plan")]
        ) { context in
          var selected: String?
          if context.device.kind == .phone { selected = try XCTUnwrap(context.selectedTab(), "a tab is selected before Quests come back on") }
          try context.setModule(.quests, on: true)
          if context.device.kind == .phone {
            XCTAssertEqual(context.selectedTab(), selected, "the rebuilt tab bar keeps the selected tab")
            XCTAssertEqual(selected, "money", "Settings moved off the hidden Today onto Money")
            try context.goBack()
            try context.goBack()
            try context.requirePresent(MoneyAccessibilityID.budgetsAdd, because: "the Money stack pushed before Quests went off stays under Settings")
            try context.goBack()
          }
          switch context.device.kind {
          case .phone:
            try context.requireReAddedTab("today")
            try context.openReAddedTab("plan", showing: PlanAccessibilityID.controlsScope)
            try context.tap(NavigationAccessibilityID.toolbarLink("quests"))
          case .pad, .mac:
            try context.openDestination(tab: "plan", destination: "quests")
          }
          try context.waitFor(QuestsAccessibilityID.listEmptyFilter)
        } assertions: { context in
          try context.requireNoIdentifier(withPrefix: QuestsAccessibilityID.listRow(""), because: "no quest is active again")
          let inactive = context.element(QuestsAccessibilityID.listFilter).descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Inactive")).firstMatch
          XCTAssertTrue(inactive.waitForExistence(timeout: FlowContext.defaultTimeout), "the Inactive segment is offered")
          inactive.tapOrClick()
          try context.requirePresent(QuestsAccessibilityID.listInactiveNote, because: "the inactive view shows")
          try context.waitUntil("the paused quest to be kept in history") { context.hasIdentifier(withPrefix: QuestsAccessibilityID.listRow("")) }
        },
      ])
  }

  private static var heroAndQuests: Flow {
    Flow(
      id: "memoir.features.hero-needs-quests", title: "Hero and Quests rules", app: "Memoir", checklist: ["12.7"], tags: ["features"], launch: everything,
      coverageExemptions: settingsParts,
      steps: [
        Step("Turn Hero off with Quests on", expected: "It is refused: Quests need Hero.") { context in
          try context.openFeatures()
          try context.flip(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.hero.rawValue))
          try context.requirePresent(SettingsAccessibilityID.featuresFailure, because: "the refusal shows")
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.hero.rawValue), "1", because: "Hero stays on")
        },
        Step("Turn Quests off, then Hero off", expected: "The second is accepted with Money on.", audit: .skip) { context in
          try context.setModule(.quests, on: false, confirmPause: true)
          try context.setModule(.hero, on: false)
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.money.rawValue), "1", because: "Money is still on")
          try context.requireAbsent(SettingsAccessibilityID.featuresFailure, because: "nothing was refused")
        },
        Step(
          "Turn Quests on", expected: "Hero turns on with it.", audit: .skip, coverageExemptions: [.label("Today"), .label("Plan"), .label("Hero")]
        ) { context in
          try context.flip(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.quests.rawValue))
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.quests.rawValue), "1", because: "Quests are on")
          try context.requireValue(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.hero.rawValue), "1", because: "Quests brought Hero")
          if context.device.kind == .phone {
            try context.openReAddedTab("hero", showing: HeroAccessibilityID.screenTabs)
            try context.openReAddedTab("plan", showing: PlanAccessibilityID.controlsScope)
            try context.openReAddedTab("today", showing: TodayAccessibilityID.screenDayName)
          }
        },
      ])
  }

  private static var body: Flow {
    Flow(
      id: "memoir.features.body-off", title: "Body off", app: "Memoir", checklist: ["12.8", "12.9"], tags: ["features"], launch: everything,
      coverageExemptions: settingsParts,
      steps: [
        Step("Turn Body off", expected: "Body & health and Weight disappear.") { context in
          try context.requireLogEntries(present: ["journal", "weight", "bodyAndHealth"], absent: [])
          try context.setModule(.body, on: false)
        } assertions: { context in
          try context.requireLogEntries(present: ["journal"], absent: ["weight", "bodyAndHealth"])
        },
        Step("Open Sync Settings", expected: "Activity's iCloud switch is not offered.") { context in
          try context.reopenFeatures()
          try context.leaveToSettingsRoot()
          try context.press(SettingsAccessibilityID.rootSync)
          try context.requirePresent(SyncAccessibilityID.activityBodyOff, because: "Body is off")
        } assertions: { context in
          try context.requireAbsent(SyncAccessibilityID.activityToggle, because: "Activity needs Body")
        },
        Step("Turn Body on again", expected: "The switch returns off.", audit: .skip) { context in
          try context.leaveToSettingsRoot()
          try context.setModule(.body, on: true)
          try context.leaveToSettingsRoot()
          try context.press(SettingsAccessibilityID.rootSync)
          try context.waitFor(SyncAccessibilityID.activityToggle)
        } assertions: { context in
          try context.requireValue(SyncAccessibilityID.activityToggle, "0", because: "Activity stays off")
          try context.requireLogEntries(present: ["weight", "bodyAndHealth"], absent: [])
        },
      ])
  }

  private static var oneModule: Flow {
    Flow(
      id: "memoir.features.one-module", title: "One module only", app: "Memoir", checklist: ["12.11"], tags: ["features"], launch: everything,
      coverageExemptions: settingsParts,
      steps: [
        Step("Turn everything but Journal off", expected: "Only Journal is on.") { context in
          try Self.requireQuestTabs(context, present: true)
          try context.requirePresent(context.tabOrSidebar("money", destination: "money"), because: "Money is on")
          try context.setModule(.quests, on: false, confirmPause: true)
          try context.setModule(.hero, on: false)
          for module in [MemoirModuleKey.money, .meals, .body] { try context.setModule(module, on: false) }
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.featuresToggle(MemoirModuleKey.journal.rawValue), "1", because: "Journal is the one module")
        },
        Step(
          "Check navigation", expected: "With Reflect the only tab there is no tab bar, and its list offers Journal; the Mac's Settings window opens on its Features tab."
        ) { context in
          switch context.device.kind {
          case .phone:
            XCTAssertFalse(context.showsTabBar, "no tab bar shows")
            try context.goBack()
            try context.goBack()
            try context.requirePresent(NavigationAccessibilityID.reflectHubRow("journal"), because: "Reflect's list is the root and offers Journal")
            try context.requireAbsent(NavigationAccessibilityID.reflectHubRow("meals"), because: "Meals is off")
            try context.requirePresent(NavigationAccessibilityID.toolbarLink("settings"), because: "Settings is in the toolbar")
          case .pad, .mac:
            try context.requireAbsent(NavigationAccessibilityID.sidebarRow("money"), because: "Money is off")
            try context.requireAbsent(NavigationAccessibilityID.sidebarRow("today"), because: "Quests are off")
            try context.requirePresent(NavigationAccessibilityID.sidebarRow("journal"), because: "Journal is on")
            guard context.device.kind == .mac else { return }
            let journal = SettingsAccessibilityID.featuresToggle(MemoirModuleKey.journal.rawValue)
            try context.closeSettingsWindow()
            try context.requireAbsent(journal, because: "the Settings window was closed")
            context.app.typeKey(",", modifierFlags: .command)
            try context.requirePresent(journal, because: "the Settings window opens on its Features tab")
          }
        },
      ])
  }

  private static var moneyOff: Flow {
    Flow(
      id: "memoir.features.money-off", title: "Money off", app: "Memoir", checklist: ["12.12"], tags: ["features"], launch: everything,
      coverageExemptions: settingsParts,
      steps: [
        Step("Open the weekly review", expected: "The review has a money section while Money is on.") { context in
          try context.requireWeeklyReviewMoney(present: true)
        },
        Step("Open Settings", expected: "Budgets and the Money tab show while Money is on.") { context in
          try context.requirePresent(context.tabOrSidebar("money", destination: "money"), because: "Money is on")
          try context.openSettings()
          try context.requirePresent(SettingsAccessibilityID.moneyBudgets, because: "Money is on")
        },
        Step("Turn Money off", expected: "Money and Budgets disappear.", audit: .skip) { context in
          try context.setModule(.money, on: false)
        } assertions: { context in
          try context.requireAbsent(context.tabOrSidebar("money", destination: "money"), because: "Money is off")
          try context.leaveToSettingsRoot()
          try context.requireAbsent(SettingsAccessibilityID.moneyBudgets, because: "Money is off")
        },
        Step("Open the weekly review again", expected: "The review's money section is gone.") { context in
          try context.requireWeeklyReviewMoney(present: false)
        },
      ])
  }

  @MainActor func testShouldToggleMeals() throws { try Self.meals.run(in: self) }
  @MainActor func testShouldPauseQuestsWhenTurnedOff() throws { try Self.questsOff.run(in: self) }
  @MainActor func testShouldKeepHeroWithQuests() throws { try Self.heroAndQuests.run(in: self) }
  @MainActor func testShouldHideBodyAndActivitySync() throws { try Self.body.run(in: self) }
  @MainActor func testShouldShowNoTabBarForOneModule() throws { try Self.oneModule.run(in: self) }
  @MainActor func testShouldHideMoneyWhenTurnedOff() throws { try Self.moneyOff.run(in: self) }
}
