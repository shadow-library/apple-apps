#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  /// Launch and footprint budgets are item 8's, from the QA audit's iPhone simulator measurements of the Debug build; the 3.0 s screen budget is this suite's own.
  /// Item 8's `MoneyBook.load` budget is not here: it is the release-only unit test `MoneyReadCostTests`.
  nonisolated final class MemoirPerformanceTests: XCTestCase {
    private struct ScreenTimes {
      var money: [Double] = []
      var budgets: [Double] = []
      var history: [Double] = []
    }

    private static let firstLaunchTimeout: TimeInterval = 180
    private static let screenTimeout: TimeInterval = 30
    private static let todayBudget = 5.5
    private static let screenBudget = 3.0
    private static let footprintBudget = 100.0
    private static let navigations = 150
    private static let tabs = ["today", "plan", "money", "reflect", "hero"]
    private static let probe = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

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
      var today: [Double] = []
      for _ in 0..<3 {
        app.terminate()
        today.append(
          PerformanceProbe.seconds {
            app.launch()
            XCTAssertTrue(PerformanceProbe.waitUntilHittable(element(app, TodayAccessibilityID.screenDayName), timeout: Self.firstLaunchTimeout))
          })
      }
      PerformanceProbe.check("memoir.large-vault.launch-to-today", today, below: Self.todayBudget, unit: "s", in: self)

      var cold = ScreenTimes()
      for _ in 0..<3 {
        app.terminate()
        app.launch()
        XCTAssertTrue(PerformanceProbe.waitUntilHittable(element(app, TodayAccessibilityID.screenDayName), timeout: Self.firstLaunchTimeout))
        enterEveryScreen(app, into: &cold)
      }
      var warm = ScreenTimes()
      for _ in 0..<3 { enterEveryScreen(app, into: &warm) }
      for (kind, times) in [("cold", cold), ("warm", warm)] {
        PerformanceProbe.check("memoir.large-vault.open-money.\(kind)", times.money, below: Self.screenBudget, unit: "s", in: self)
        PerformanceProbe.check("memoir.large-vault.open-budgets.\(kind)", times.budgets, below: Self.screenBudget, unit: "s", in: self)
        PerformanceProbe.check("memoir.large-vault.open-history.\(kind)", times.history, below: Self.screenBudget, unit: "s", in: self)
      }
    }

    @MainActor
    func testShouldRecordTheClockAndMemoryOfOpeningMoney() throws {
      let app = try seededLargeVault()
      let options = XCTMeasureOptions()
      options.iterationCount = 3
      measure(metrics: [XCTClockMetric(), XCTMemoryMetric(application: app)], options: options) {
        _ = open(app, NavigationAccessibilityID.tab("money"), until: first(app, withPrefix: MoneyAccessibilityID.overviewSpentTotal("")))
        _ = open(app, NavigationAccessibilityID.tab("today"), until: element(app, TodayAccessibilityID.screenDayName))
      }
    }

    @MainActor
    func testShouldStayWithinItsFootprintAfterManyNavigations() throws {
      let app = try seededLargeVault()
      var samples: [Double] = []
      for navigation in 0..<Self.navigations {
        let tab = element(app, NavigationAccessibilityID.tab(Self.tabs[(navigation + 1) % Self.tabs.count]))
        XCTAssertTrue(tab.waitForExistence(timeout: Self.screenTimeout), "navigation \(navigation)")
        tab.tap()
        if (navigation + 1).isMultiple(of: 30) { print("PERF memoir.footprint.after-\(navigation + 1): \(try PerformanceProbe.footprintMegabytes(ofApp: "Memoir")) MB") }
      }
      XCTAssertEqual(app.state, .runningForeground)
      samples.append(try PerformanceProbe.footprintMegabytes(ofApp: "Memoir"))
      PerformanceProbe.check("memoir.large-vault.footprint", samples, below: Self.footprintBudget, unit: "MB", in: self)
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
      XCTAssertTrue(PerformanceProbe.waitUntilHittable(element(app, TodayAccessibilityID.screenDayName), timeout: Self.firstLaunchTimeout), "the large vault seeds")
      return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Starts and ends on Today. Each marker is a figure or a row that only loaded data draws, never a toolbar item or a filter.
    @MainActor
    private func enterEveryScreen(_ app: XCUIApplication, into times: inout ScreenTimes) {
      times.money.append(open(app, NavigationAccessibilityID.tab("money"), until: first(app, withPrefix: MoneyAccessibilityID.overviewSpentTotal(""))))
      let manage = element(app, MoneyAccessibilityID.overviewBudgetsManage)
      for _ in 0..<8 where !manage.isHittable { app.swipeUp() }
      times.budgets.append(open(app, MoneyAccessibilityID.overviewBudgetsManage, until: first(app, withPrefix: String(MoneyAccessibilityID.budgetRow(Self.probe).dropLast(36)))))
      back(app)
      let spent = first(app, withPrefix: MoneyAccessibilityID.overviewSpentTotal(""))
      for _ in 0..<8 where !spent.isHittable { app.swipeDown() }
      element(app, NavigationAccessibilityID.tab("reflect")).tap()
      times.history.append(open(app, NavigationAccessibilityID.reflectHubRow("history"), until: first(app, withPrefix: ReflectAccessibilityID.historyRow(""))))
      back(app)
      element(app, NavigationAccessibilityID.tab("today")).tap()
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

    @MainActor
    private func back(_ app: XCUIApplication) {
      let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
      XCTAssertTrue(back.waitForExistence(timeout: Self.screenTimeout), "a back button")
      back.tap()
    }
  }
#endif
