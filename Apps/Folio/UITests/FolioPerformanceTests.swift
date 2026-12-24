#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  /// The budgets are targets that no run of this app has measured yet.
  nonisolated final class FolioPerformanceTests: XCTestCase {
    private struct Times {
      var page: [Double] = []
      var database: [Double] = []
      var search: [Double] = []
    }

    private static let seedingTimeout: TimeInterval = 240
    private static let screenTimeout: TimeInterval = 30
    private static let launchBudget = 5.0
    private static let pageBudget = 2.0
    private static let databaseBudget = 3.0
    /// From the last letter typed, with the pause the field waits for more.
    private static let searchBudget = 3.0

    @MainActor
    override func setUp() async throws {
      try PerformanceProbe.requireRun()
      continueAfterFailure = false
      executionTimeAllowance = 900
    }

    /// XCTest returns no metric value to the test, so the first-frame time is read from the "AppLaunch" average this prints.
    @MainActor
    func testShouldRecordTheLaunchToTheFirstFrame() throws {
      let app = try application("empty", vault: .memory)
      let options = XCTMeasureOptions()
      options.iterationCount = 5
      measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) { app.launch() }
    }

    @MainActor
    func testShouldStayQuickInALargeWorkspace() throws {
      let app = try seeded()
      var launches: [Double] = []
      for _ in 0..<3 {
        app.terminate()
        launches.append(
          PerformanceProbe.seconds {
            app.launch()
            XCTAssertTrue(PerformanceProbe.waitUntilHittable(row(app, "folder-01"), timeout: Self.screenTimeout), "the workspace lists its folders")
          })
      }
      PerformanceProbe.check("folio.large.launch-to-workspace", launches, below: Self.launchBudget, unit: "s", in: self)

      var times = Times()
      for _ in 0..<3 { visit(app, into: &times) }
      PerformanceProbe.check("folio.large.open-long-page", times.page, below: Self.pageBudget, unit: "s", in: self)
      PerformanceProbe.check("folio.large.open-database", times.database, below: Self.databaseBudget, unit: "s", in: self)
      PerformanceProbe.check("folio.large.search", times.search, below: Self.searchBudget, unit: "s", in: self)
      print("PERF folio.large.footprint: \(try PerformanceProbe.footprintMegabytes(ofApp: "Folio")) MB")
    }

    /// Opens the page of 500 blocks and the database of 2,000 rows, and finds the one page of a thousand that has the words.
    @MainActor
    private func visit(_ app: XCUIApplication, into times: inout Times) {
      let search = AppAccessibilityID.tab("search")
      let workspace = AppAccessibilityID.tab("workspace")
      times.page.append(open(app, row(app, "long-page"), until: element(app, FolioRow.text(block("long-page", "section-01")))))
      element(app, workspace).tap()
      let cell = DatabaseLayoutsAccessibilityID.tableCell(page("record-0001"), "title")
      times.database.append(open(app, row(app, "records"), until: element(app, cell)))
      element(app, workspace).tap()
      element(app, search).tap()
      let field = element(app, SearchAccessibilityID.field)
      XCTAssertTrue(PerformanceProbe.waitUntilHittable(field, timeout: Self.screenTimeout), "the search field")
      let clear = element(app, SearchAccessibilityID.clearText)
      if clear.exists { clear.tap() }
      field.tap()
      field.typeText("saffron lanter")
      let hit = element(app, FolioRow.hit(page("page-07-4-08")))
      times.search.append(
        PerformanceProbe.seconds {
          field.typeText("n")
          XCTAssertTrue(PerformanceProbe.waitUntilHittable(hit, timeout: Self.screenTimeout), "the one page with the words")
        })
      // The page that was found puts the keyboard away, which covers the tabs.
      hit.tap()
      XCTAssertTrue(element(app, PageAccessibilityID.title).waitForExistence(timeout: Self.screenTimeout), "the page that was found")
      element(app, search).tap()
      element(app, workspace).tap()
    }

    @MainActor
    private func application(_ scenario: String, vault: UITestLaunchOptions.Vault) throws -> XCUIApplication {
      let launch = FolioFlows.launch(scenario, vault: vault)
      let app = XCUIApplication()
      let run = vault == .disk ? "perf-\(UUID().uuidString.prefix(8).lowercased())" : nil
      app.launchArguments = try launch.arguments(runID: run, vaultKey: vault == .disk ? "performance" : nil)
      app.launchEnvironment = launch.environment(merging: app.launchEnvironment)
      return app
    }

    /// A disk vault, so only this first launch pays for writing it.
    @MainActor
    private func seeded() throws -> XCUIApplication {
      let app = try application("large", vault: .disk)
      app.launch()
      XCTAssertTrue(PerformanceProbe.waitUntilHittable(row(app, "folder-01"), timeout: Self.seedingTimeout), "the large workspace is written")
      return app
    }

    @MainActor
    private func open(_ app: XCUIApplication, _ target: XCUIElement, until marker: XCUIElement) -> TimeInterval {
      for _ in 0..<4 where !target.isHittable { app.swipeUp() }
      XCTAssertTrue(PerformanceProbe.waitUntilHittable(target, timeout: Self.screenTimeout), "\(target) is in the list")
      return PerformanceProbe.seconds {
        target.tap()
        XCTAssertTrue(PerformanceProbe.waitUntilHittable(marker, timeout: Self.screenTimeout), "\(target) shows its content")
      }
    }

    @MainActor
    private func page(_ key: String) -> String { Seeded.id("fo_page", key, in: "large") }

    @MainActor
    private func block(_ page: String, _ key: String) -> String { Seeded.id("fo_block", "\(page).\(key)", in: "large") }

    @MainActor
    private func row(_ app: XCUIApplication, _ key: String) -> XCUIElement { element(app, FolioRow.outline(page(key))) }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
  }
#endif
