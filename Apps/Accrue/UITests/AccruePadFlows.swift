import ShadowUITesting
import XCTest

nonisolated final class AccruePadFlows: XCTestCase {
  @MainActor
  func testShouldWalkTheSidebarInPortrait() throws {
    try Self.sidebar(.portrait).run(in: self)
  }

  @MainActor
  func testShouldWalkTheSidebarInLandscape() throws {
    try Self.sidebar(.landscape).run(in: self)
  }

  @MainActor
  func testShouldShowEachSectionAfterADetailPage() throws {
    let coffee = ScenarioRecord.id(.preset, "money-history", "coffee")
    try Flow(
      id: "accrue.pad.section-after-detail", title: "Choosing a section while a page is open shows that section's data, never a spinner", app: "Accrue", tags: ["pad", "money"],
      launch: AccrueLaunch.moneyHistory, devices: [.pad], orientation: .landscape, coverageExemptions: .menuButtons + Self.systemSidebarToggle,
      steps: [
        Step("Open a budget, then choose Overview", expected: "Overview shows its budgets.") { context in
          try context.waitFor(AccrueScreen.overview.anchor)
          try Self.openSidebarRow(.budgets, context: context)
          try context.press(MoneyAccessibilityID.budgetRow(ScenarioRecord.main))
          try context.waitFor(MoneyAccessibilityID.budgetFormLimit)
          try Self.openSidebarRow(.overview, context: context)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main))
        },
        Step("Open a budget from Overview, then choose Budgets", expected: "Budgets shows its rows.") { context in
          try context.press(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main))
          try context.waitFor(MoneyAccessibilityID.budgetFormLimit)
          try Self.openSidebarRow(.budgets, context: context)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.budgetRow(ScenarioRecord.main))
        },
        Step("Open a preset, then choose Overview and Budgets in turn", expected: "Each shows its data.") { context in
          try Self.openSidebarRow(.presets, context: context)
          try context.press(MoneyAccessibilityID.presetRow(coffee))
          try context.waitFor(MoneyAccessibilityID.presetFormSave)
          try Self.openSidebarRow(.overview, context: context)
          try context.waitFor(MoneyAccessibilityID.overviewBudget(ScenarioRecord.main))
          try Self.openSidebarRow(.budgets, context: context)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.budgetRow(ScenarioRecord.main))
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAskBeforeLeavingAHalfFilledForm() throws {
    try Flow(
      id: "accrue.pad.section-from-unsaved-form", title: "Choosing a section over a half-filled form asks first", app: "Accrue", tags: ["pad", "money"],
      launch: AccrueLaunch.moneyHistory, devices: [.pad], orientation: .landscape, coverageExemptions: .menuButtons + Self.systemSidebarToggle,
      steps: [
        Step("Fill in part of an expense and choose Budgets", expected: "The app asks whether to discard it.") { context in
          try context.openExpenseForm()
          try context.enter("42", into: MoneyAccessibilityID.expenseFormAmount)
          try Self.openSidebarRow(.budgets, context: context)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.formDiscard)
        },
        Step("Keep editing", expected: "The form stays with what was typed.") { context in
          try context.tap(MoneyAccessibilityID.formKeepEditing)
          try context.waitForAbsence(MoneyAccessibilityID.formDiscard)
        } assertions: { context in
          try context.requireValue(MoneyAccessibilityID.expenseFormAmount, "42", because: "nothing was discarded")
        },
        Step("Choose Budgets again and discard", expected: "Budgets opens with its rows.") { context in
          try Self.openSidebarRow(.budgets, context: context)
          try context.tap(MoneyAccessibilityID.formDiscard)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.budgetRow(ScenarioRecord.main))
          try context.requireAbsent(MoneyAccessibilityID.expenseFormAmount, because: "the form was discarded")
        },
      ]
    ).run(in: self)
  }

  /// The split view's own toggle carries no identifier.
  private static let systemSidebarToggle: [CoverageExemption] = [.label("Hide Sidebar"), .label("Show Sidebar")]

  @MainActor
  private static func sidebar(_ orientation: UITestOrientation) -> Flow {
    Flow(
      id: "accrue.pad.sidebar-\(orientation.rawValue)", title: "The iPad's sidebar reaches every section, from Overview to Settings (\(orientation.rawValue))", app: "Accrue",
      tags: ["pad", "smoke"], launch: AccrueLaunch.moneyHistory, devices: [.pad], orientation: orientation, coverageExemptions: .menuButtons + systemSidebarToggle,
      steps: [
        Step("Launch on Overview", expected: "Overview adds expenses and logs presets itself, without the phone's bar.") { context in
          try context.waitFor(AccrueScreen.overview.anchor)
        } assertions: { context in
          try context.requirePresent(MoneyAccessibilityID.overviewAddExpense, because: "the sidebar layout adds from Overview's toolbar")
          try context.requirePresent(MoneyAccessibilityID.overviewPresetsEdit, because: "the sidebar layout lists the presets on Overview")
          try context.requireAbsent(NavigationAccessibilityID.quickAddExpense, because: "the bar belongs to the tabs")
        },
        section(.expenses, shows: MoneyAccessibilityID.expensesSummary),
        section(.budgets, shows: MoneyAccessibilityID.budgetRow(ScenarioRecord.main)),
        section(.subscriptions, shows: MoneyAccessibilityID.subscriptionRow(ScenarioRecord.id(.subscription, "money-history", "music"))),
        section(.savings, shows: MoneyAccessibilityID.savingsStanding("EUR")),
        section(.categories, shows: MoneyAccessibilityID.categoryRowMenu("pets")),
        section(.presets, shows: MoneyAccessibilityID.presetRow(ScenarioRecord.id(.preset, "money-history", "coffee"))),
        section(.ask, shows: AskAccessibilityID.consent),
        section(.settings, shows: SettingsAccessibilityID.rootSync),
      ])
  }

  @MainActor
  private static func section(_ screen: AccrueScreen, shows content: String) -> Step {
    Step("Open \(screen.rawValue.capitalized)", expected: "It shows its own data inside the window.") { context in
      try openSidebarRow(screen, context: context)
      try context.waitFor(screen.anchor)
    } assertions: { context in
      let frame = try context.waitFor(content).frame
      let window = context.app.windows.firstMatch.frame
      guard frame.minX >= window.minX, frame.maxX <= window.maxX else { throw FlowExpectationFailure("“\(content)” runs past the window's sides") }
    }
  }

  /// The sidebar is a lazy list: in landscape its lower rows exist only once it has been scrolled to them.
  @MainActor
  private static func openSidebarRow(_ screen: AccrueScreen, context: FlowContext) throws {
    let row = context.element(NavigationAccessibilityID.sidebarRow(screen.rawValue))
    let top = context.element(NavigationAccessibilityID.sidebarRow(AccrueScreen.overview.rawValue))
    #if os(iOS)
      for _ in 0..<4 where !row.exists && top.exists { top.swipeUp() }
    #endif
    try context.tap(NavigationAccessibilityID.sidebarRow(screen.rawValue))
  }
}
