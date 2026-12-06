import ShadowUITesting
import XCTest

nonisolated final class ReaderSmokeFlows: XCTestCase {
  private static var launch: Flow {
    Flow(
      id: "reader.smoke.launch", title: "Reader launches", app: "Reader", tags: ["smoke"],
      steps: [
        Step("Launch", expected: "Reader opens on its tabs.", audit: .skip) { context in
          try context.waitFor(AppAccessibilityID.root)
        }
      ])
  }

  @MainActor
  func testShouldLaunch() throws {
    try Self.launch.run(in: self)
  }
}
