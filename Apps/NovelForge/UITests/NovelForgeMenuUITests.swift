#if os(macOS)
  import XCTest

  nonisolated final class NovelForgeMenuUITests: XCTestCase {
    override func setUpWithError() throws {
      continueAfterFailure = false
    }

    @MainActor
    func testShouldOfferTheMacMenuCommands() throws {
      let app = XCUIApplication()
      app.launchArguments = ["-ShadowDemo", "YES", "-ShadowUITest", "YES", "-ApplePersistenceIgnoreState", "YES"]
      app.launch()
      XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 60), "Novel Forge opens a window")

      assertMenu("File", of: app, has: ["New Novel", "New Window"])
      assertMenu("View", of: app, has: ["Overview", "Chapters", "Story", "Story Bible", "Notebook", "Chat"])
      assertMenu("View", of: app, lacks: ["Show Tab Bar", "Show All Tabs"])
      assertMenu("Help", of: app, lacks: ["Novel Forge Help"])
      XCTAssertTrue(items(of: "View", in: app).contains { $0 == "Show Sidebar" || $0 == "Hide Sidebar" }, "View has the sidebar toggle")

      app.typeKey("n", modifierFlags: [.command, .shift])
      XCTAssertTrue(app.windows.element(boundBy: 1).waitForExistence(timeout: 15), "Shift-Command-N opens a second window")
    }

    @MainActor
    private func items(of menu: String, in app: XCUIApplication) -> [String] {
      let bar = app.menuBars.menuBarItems[menu]
      bar.click()
      defer { app.typeKey(.escape, modifierFlags: []) }
      _ = bar.menus.menuItems.firstMatch.waitForExistence(timeout: 5)
      return bar.menus.menuItems.allElementsBoundByIndex.map(\.title)
    }

    @MainActor
    private func assertMenu(_ menu: String, of app: XCUIApplication, has titles: [String]) {
      let present = items(of: menu, in: app)
      for title in titles { XCTAssertTrue(present.contains(title), "\(menu) has \(title); it has \(present)") }
    }

    @MainActor
    private func assertMenu(_ menu: String, of app: XCUIApplication, lacks titles: [String]) {
      let present = items(of: menu, in: app)
      for title in titles { XCTAssertFalse(present.contains(title), "\(menu) has no \(title); it has \(present)") }
    }
  }
#endif
