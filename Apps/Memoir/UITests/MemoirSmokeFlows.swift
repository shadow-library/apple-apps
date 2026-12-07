import ShadowUITesting
import XCTest

nonisolated final class MemoirSmokeFlows: XCTestCase {
  private static let welcome = OnboardingAccessibilityID.welcomeTitle
  private static let today = TodayAccessibilityID.screenDayName

  private static var launch: Flow {
    Flow(
      id: "memoir.smoke.launch", title: "Memoir launches", app: "Memoir", tags: ["smoke"],
      steps: [
        Step("Launch", expected: "Memoir opens on its welcome for an empty vault or a device it has not welcomed, or on Today, never on both or on neither.", audit: .skip) {
          context in
          try context.waitUntil("the welcome or the Today marker", timeout: 60) { context.exists(Self.welcome) || context.exists(Self.today) }
        } assertions: { context in
          XCTAssertNotEqual(context.exists(Self.welcome), context.exists(Self.today), "exactly one of the two first screens is showing")
        }
      ])
  }

  @MainActor
  func testShouldLaunch() throws {
    try Self.launch.run(in: self)
  }
}
