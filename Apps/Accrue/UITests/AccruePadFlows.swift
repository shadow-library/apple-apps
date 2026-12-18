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
        section(.budgets, shows: MoneyAccessibilityID.budgetRow(ScenarioRecord.home)),
        section(.subscriptions, shows: MoneyAccessibilityID.subscriptionRow(ScenarioRecord.id(.subscription, "money-history", "music"))),
        section(.savings, shows: MoneyAccessibilityID.savingsStanding),
        section(.categories, shows: MoneyAccessibilityID.categoryRowMenu("pets")),
        section(.presets, shows: MoneyAccessibilityID.presetRow(ScenarioRecord.id(.preset, "money-history", "coffee"))),
        section(.ask, shows: AskAccessibilityID.consent),
        section(.settings, shows: SettingsAccessibilityID.moneyHomeCurrency),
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
