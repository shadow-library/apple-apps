#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  /// The budgets are targets that no run of this app has measured yet.
  nonisolated final class AccruePerformanceTests: XCTestCase {
    private struct ScreenTimes {
      var expenses: [Double] = []
      var budgets: [Double] = []
      var savings: [Double] = []
    }

    private static let firstLaunchTimeout: TimeInterval = 180
    private static let screenTimeout: TimeInterval = 30
    private static let overviewBudget = 5.5
    private static let screenBudget = 3.0
    private static let footprintBudget = 100.0
    private static let navigations = 150
    private static let tabs: [AccrueScreen] = [.overview, .expenses, .budgets, .subscriptions, .savings]

    @MainActor
    override func setUp() async throws {
      try PerformanceProbe.requireRun()
      continueAfterFailure = false
      executionTimeAllowance = 900
    }

    /// XCTest returns no metric value to the test, so the 3.0 s first-frame budget is read from the "AppLaunch" average this prints.
    @MainActor
    func testShouldRecordTheLaunchToTheFirstFrame() throws {
      let app = try application("everything-default", vault: .memory)
      let options = XCTMeasureOptions()
      options.iterationCount = 5
      measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) { app.launch() }
    }

    @MainActor
    func testShouldOpenTheLargeVaultWithinItsReadinessBudgets() throws {
      let app = try seededLargeVault()
      var overview: [Double] = []
      for _ in 0..<3 {
        app.terminate()
        overview.append(
          PerformanceProbe.seconds {
            app.launch()
            XCTAssertTrue(PerformanceProbe.waitUntilHittable(spentTotal(app), timeout: Self.firstLaunchTimeout))
          })
      }
      PerformanceProbe.check("accrue.large-vault.launch-to-overview", overview, below: Self.overviewBudget, unit: "s", in: self)

      var cold = ScreenTimes()
      for _ in 0..<3 {
        app.terminate()
        app.launch()
        XCTAssertTrue(PerformanceProbe.waitUntilHittable(spentTotal(app), timeout: Self.firstLaunchTimeout))
        enterEveryScreen(app, into: &cold)
      }
      var warm = ScreenTimes()
      for _ in 0..<3 { enterEveryScreen(app, into: &warm) }
      for (kind, times) in [("cold", cold), ("warm", warm)] {
        PerformanceProbe.check("accrue.large-vault.open-expenses.\(kind)", times.expenses, below: Self.screenBudget, unit: "s", in: self)
        PerformanceProbe.check("accrue.large-vault.open-budgets.\(kind)", times.budgets, below: Self.screenBudget, unit: "s", in: self)
        PerformanceProbe.check("accrue.large-vault.open-savings.\(kind)", times.savings, below: Self.screenBudget, unit: "s", in: self)
      }
    }

    @MainActor
    func testShouldRecordTheClockAndMemoryOfOpeningExpenses() throws {
      let app = try seededLargeVault()
      let options = XCTMeasureOptions()
      options.iterationCount = 3
      measure(metrics: [XCTClockMetric(), XCTMemoryMetric(application: app)], options: options) {
        _ = open(app, NavigationAccessibilityID.tab("expenses"), until: element(app, MoneyAccessibilityID.expensesSummary))
        _ = open(app, NavigationAccessibilityID.tab("overview"), until: spentTotal(app))
      }
    }

    @MainActor
    func testShouldStayWithinItsFootprintAfterManyNavigations() throws {
      let app = try seededLargeVault()
      var samples: [Double] = []
      for navigation in 0..<Self.navigations {
        let tab = element(app, NavigationAccessibilityID.tab(Self.tabs[(navigation + 1) % Self.tabs.count].rawValue))
        XCTAssertTrue(tab.waitForExistence(timeout: Self.screenTimeout), "navigation \(navigation)")
        tab.tap()
        if (navigation + 1).isMultiple(of: 30) { print("PERF accrue.footprint.after-\(navigation + 1): \(try PerformanceProbe.footprintMegabytes(ofApp: "Accrue")) MB") }
      }
      XCTAssertEqual(app.state, .runningForeground)
      samples.append(try PerformanceProbe.footprintMegabytes(ofApp: "Accrue"))
      PerformanceProbe.check("accrue.large-vault.footprint", samples, below: Self.footprintBudget, unit: "MB", in: self)
    }

    @MainActor
    private func application(_ scenario: String, vault: UITestLaunchOptions.Vault) throws -> XCUIApplication {
      let launch = UITestLaunch(scenario: scenario, vault: vault)
      let app = XCUIApplication()
      let run = vault == .disk ? "perf-\(UUID().uuidString.prefix(8).lowercased())" : nil
      app.launchArguments = try launch.arguments(runID: run, vaultKey: vault == .disk ? "performance" : nil)
      app.launchEnvironment = launch.environment(merging: app.launchEnvironment)
      return app
    }

    /// A disk vault, so only this first launch pays for seeding it.
    @MainActor
    private func seededLargeVault() throws -> XCUIApplication {
      let app = try application("large-vault", vault: .disk)
      app.launch()
      XCTAssertTrue(PerformanceProbe.waitUntilHittable(spentTotal(app), timeout: Self.firstLaunchTimeout), "the large vault seeds")
      return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    @MainActor
    private func spentTotal(_ app: XCUIApplication) -> XCUIElement { first(app, withPrefix: MoneyAccessibilityID.overviewSpentTotal("")) }

    /// Starts and ends on Overview. Each marker is a figure or a row that only loaded data draws, never a toolbar item or a filter.
    @MainActor
    private func enterEveryScreen(_ app: XCUIApplication, into times: inout ScreenTimes) {
      times.expenses.append(open(app, NavigationAccessibilityID.tab("expenses"), until: element(app, MoneyAccessibilityID.expensesSummary)))
      times.budgets.append(open(app, NavigationAccessibilityID.tab("budgets"), until: first(app, withPrefix: MoneyRowPrefix.budget)))
      times.savings.append(open(app, NavigationAccessibilityID.tab("savings"), until: element(app, MoneyAccessibilityID.savingsStanding)))
      element(app, NavigationAccessibilityID.tab("overview")).tap()
    }

    @MainActor
    private func first(_ app: XCUIApplication, withPrefix prefix: String) -> XCUIElement {
      app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    @MainActor
    private func open(_ app: XCUIApplication, _ control: String, until marker: XCUIElement) -> TimeInterval {
      let target = element(app, control)
      XCTAssertTrue(target.waitForExistence(timeout: Self.screenTimeout), control)
      return PerformanceProbe.seconds {
        target.tap()
        XCTAssertTrue(PerformanceProbe.waitUntilHittable(marker, timeout: Self.screenTimeout), "\(control) shows its data")
      }
    }
  }
#endif
