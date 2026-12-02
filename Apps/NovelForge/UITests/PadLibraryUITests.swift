#if os(iOS)
  import ShadowCore
  import XCTest

  nonisolated final class PadLibraryUITests: XCTestCase {
    override func setUpWithError() throws {
      continueAfterFailure = false
      try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The three-column shell is the iPad's layout")
    }

    @MainActor
    func testShouldShowALibraryRowWithAtMostOneTapInPortrait() {
      XCTAssertTrue(Self.libraryRowAfterAtMostOneTap(in: .portrait), "The library was not reachable in one tap")
    }

    @MainActor
    func testShouldShowALibraryRowWithAtMostOneTapInLandscape() {
      XCTAssertTrue(Self.libraryRowAfterAtMostOneTap(in: .landscapeLeft), "The library was not reachable in one tap")
    }

    @MainActor
    private static func libraryRowAfterAtMostOneTap(in orientation: UIDeviceOrientation) -> Bool {
      XCUIDevice.shared.orientation = orientation
      let app = XCUIApplication()
      app.launchArguments = ["-ShadowDemo", "YES", "-ShadowUITest", "YES"]
      app.launch()
      guard app.otherElements[ShellAccessibilityID.demoBanner.id].waitForExistence(timeout: 40) else { return false }
      let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", LibraryAccessibilityID.novelRowBase)).firstMatch
      if row.waitForExistence(timeout: 5), row.isHittable { return true }
      let toggle = app.buttons["ToggleSidebar"].firstMatch
      guard toggle.waitForExistence(timeout: 5) else { return false }
      toggle.tap()
      return row.waitForExistence(timeout: 10) && row.isHittable
    }
  }
#endif
