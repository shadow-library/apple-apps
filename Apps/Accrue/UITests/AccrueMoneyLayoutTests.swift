import Foundation
import ShadowCore
import ShadowUITesting
import XCTest

/// Plain XCTest rather than a Flow: these check layout and traits at one size, which a Flow's step report cannot express.
nonisolated final class AccrueMoneyLayoutTests: XCTestCase {
  @MainActor
  override func setUp() async throws {
    try XCTSkipIf(UITestDevice.current.kind != .phone, "These check the iPhone's compact screens; the sidebar layout belongs to AccruePadFlows and the Mac's flows")
  }

  @MainActor
  private func launch(_ scenario: String, accessibilitySize: Bool = false) throws -> XCUIApplication {
    let launch = UITestLaunch(scenario: scenario)
    let app = XCUIApplication()
    var arguments = try launch.arguments(runID: nil)
    if accessibilitySize { arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
    app.launchArguments = arguments
    app.launchEnvironment = launch.environment(merging: app.launchEnvironment)
    app.launch()
    return app
  }

  @MainActor
  private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }

  @MainActor
  private func reveal(_ app: XCUIApplication, _ id: String) {
    let target = element(app, id)
    _ = target.waitForExistence(timeout: 10)
    for _ in 0..<12 where !(target.exists && target.isHittable) { app.swipeUp(velocity: .slow) }
  }

  @MainActor
  private func tap(_ app: XCUIApplication, _ id: String) {
    reveal(app, id)
    element(app, id).tap()
  }

  @MainActor
  private func open(_ app: XCUIApplication, _ screen: AccrueScreen) {
    let tab = element(app, NavigationAccessibilityID.tab(screen.rawValue))
    let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: tab)
    XCTAssertEqual(XCTWaiter().wait(for: [hittable], timeout: 20), .completed, "the \(screen.rawValue) tab is on screen")
    tab.tap()
    XCTAssertTrue(element(app, screen.anchor).waitForExistence(timeout: 10))
  }

  @MainActor
  func testShouldDisableTheBudgetCurrencyPickerOfASavedBudget() throws {
    let app = try launch("money-history")
    open(app, .budgets)
    let budget = element(app, MoneyAccessibilityID.budgetRow(ScenarioRecord.main))
    XCTAssertTrue(budget.waitForExistence(timeout: 10))
    budget.tap()
    let picker = element(app, MoneyAccessibilityID.budgetFormCurrency)
    XCTAssertTrue(picker.waitForExistence(timeout: 10))
    XCTAssertFalse(picker.isEnabled, "a disabled picker reports the not-enabled trait")
  }

  @MainActor
  private func subtitle(_ app: XCUIApplication) -> XCUIElement {
    let spent = Decimal(string: "537.50")!.formatted(.currency(code: "EUR").locale(Locale(identifier: "en_US")))
    return app.navigationBars.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", spent)).firstMatch
  }

  @MainActor
  func testShouldShowTheSpendingSubtitleOnlyBelowAccessibilitySizes() throws {
    try UITestEnvironment.current.requireDefaultContentSize()
    let normal = try launch("money-history")
    open(normal, .overview)
    XCTAssertTrue(subtitle(normal).waitForExistence(timeout: 10), "the control: the subtitle with the month's spending shows at the default size")
    normal.terminate()

    let large = try launch("money-history", accessibilitySize: true)
    open(large, .overview)
    XCTAssertFalse(subtitle(large).waitForExistence(timeout: 3), "the subtitle that clipped the large title is left out at accessibility sizes")
  }

  @MainActor
  func testShouldStackExpenseRowsAtAccessibilitySizes() throws {
    let app = try launch("money-history", accessibilitySize: true)
    open(app, .overview)
    tap(app, MoneyAccessibilityID.overviewExpensesSeeAll)
    let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", MoneyRowPrefix.expense))
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
    let first = rows.element(boundBy: 0)
    let second = rows.element(boundBy: 1)
    XCTAssertLessThanOrEqual(first.frame.maxY, second.frame.minY, "rows do not touch")
    XCTAssertGreaterThan(first.frame.height, 150, "the title wraps and the amount sits under it")
    let spoken = Decimal(string: "130.00")!.formatted(.currency(code: "EUR").presentation(.fullName).locale(Locale(identifier: "en_US")))
    XCTAssertTrue(first.label.contains(spoken), "the row speaks its amount as spent, in the currency's name: \(first.label)")
  }

  @MainActor
  func testShouldShowADeletedGoalNoticeAndGoBack() throws {
    let app = try launch("goal-ready")
    open(app, .savings)
    let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", MoneyRowPrefix.goal)).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    row.tap()
    tap(app, MoneyAccessibilityID.goalDelete)
    tap(app, MoneyAccessibilityID.goalConfirm)
    XCTAssertTrue(element(app, MoneyAccessibilityID.goalNoticeDeleted).waitForExistence(timeout: 10))
    element(app, MoneyAccessibilityID.goalDeletedBack).tap()
    XCTAssertTrue(element(app, MoneyAccessibilityID.goalsAdd).waitForExistence(timeout: 10))
  }

  @MainActor
  func testShouldGroupEndedTripsBehindAShowAllButton() throws {
    let app = try launch("large-vault")
    open(app, .budgets)
    reveal(app, MoneyAccessibilityID.budgetsEndedShowAll)
    let button = element(app, MoneyAccessibilityID.budgetsEndedShowAll)
    XCTAssertTrue(button.exists)
    button.tap()
    XCTAssertFalse(button.waitForExistence(timeout: 2))
  }
}
