import ShadowUITesting
import XCTest

nonisolated final class MemoirPadFlows: XCTestCase {
  /// QA-011: the hero card was squeezed into a narrow column in iPad portrait.
  private static let minimumHeroCardWidth: CGFloat = 300
  /// The split view's own toggle carries no identifier.
  private static let systemSidebarToggle: [CoverageExemption] = [.label("Hide Sidebar"), .label("Show Sidebar")]

  @MainActor
  func testShouldWalkTheSidebarInPortrait() throws {
    try Self.sidebar(.portrait).run(in: self)
  }

  @MainActor
  func testShouldWalkTheSidebarInLandscape() throws {
    try Self.sidebar(.landscape).run(in: self)
  }

  private static func sidebar(_ orientation: UITestOrientation) -> Flow {
    Flow(
      id: "memoir.pad.sidebar-\(orientation.rawValue)", title: "The iPad's sidebar reaches every area (\(orientation.rawValue))", app: "Memoir",
      tags: ["pad", "smoke"], launch: UITestLaunch(scenario: "everything-default"), devices: [.pad], orientation: orientation,
      coverageExemptions: Self.systemSidebarToggle,
      steps: [
        Step("Launch on Today", expected: "Today shows its day and a hero card at least 300 pt wide.") { context in
          try context.waitFor(TodayAccessibilityID.screenDayName)
        } assertions: { context in
          let card = try context.waitFor(TodayAccessibilityID.heroCardCard)
          try Self.expect(card.frame.width >= Self.minimumHeroCardWidth, "the hero card is \(Int(card.frame.width)) pt wide, under \(Int(Self.minimumHeroCardWidth))")
        },
        Step("Open the Planning Board", expected: "The board shows its scope.") { context in
          try Self.openSidebarRow("planningBoard", context: context)
          try context.waitFor(PlanAccessibilityID.controlsScope)
        },
        Step("Open Money", expected: "Money's overview offers Add expense.") { context in
          try Self.openSidebarRow("money", context: context)
          try context.waitFor(MoneyAccessibilityID.overviewAddExpense)
        },
        Step("Open History", expected: "History shows its filters inside the window.") { context in
          try Self.openSidebarRow("history", context: context)
          try context.waitFor(ReflectAccessibilityID.historyFilterAll)
        } assertions: { context in
          let window = context.app.windows.firstMatch.frame
          try Self.expect(window.contains(context.element(ReflectAccessibilityID.historyFilterAll).frame), "the filters are inside the window")
        },
        Step("Open Hero", expected: "Hero shows its tabs.") { context in
          try Self.openSidebarRow("hero", context: context)
          try context.waitFor(HeroAccessibilityID.screenTabs)
        },
        Step("Open Settings", expected: "Settings opens on its profile.", coverageExemptions: [.descendants(of: .datePicker)]) { context in
          try Self.openSidebarRow("settings", context: context)
          try context.waitFor(SettingsAccessibilityID.profileDisplayedTitle)
        },
      ])
  }

  /// The sidebar is a lazy list: in landscape its lower rows exist only once it has been scrolled to them.
  @MainActor
  private static func openSidebarRow(_ destination: String, context: FlowContext, file: StaticString = #filePath, line: UInt = #line) throws {
    let row = context.element(NavigationAccessibilityID.sidebarRow(destination))
    let top = context.element(NavigationAccessibilityID.sidebarRow("today"))
    for _ in 0..<4 where !row.exists && top.exists { top.swipeUp() }
    try context.tap(NavigationAccessibilityID.sidebarRow(destination), file: file, line: line)
  }

  private static func expect(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
    guard condition else { throw FlowExpectationFailure(message, file: file, line: line) }
  }
}
