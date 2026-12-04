import ShadowUITesting
import XCTest

nonisolated final class MemoirSmokeFlows: XCTestCase {
  private static let onboarding = OnboardingAccessibilityID.purposeCustom
  private static let today = TodayAccessibilityID.screenDayName

  private static var launch: Flow {
    Flow(
      id: "memoir.smoke.launch", title: "Memoir launches", app: "Memoir", tags: ["smoke"],
      steps: [
        Step("Launch", expected: "Memoir opens on onboarding for an empty vault, or on Today for a vault that is set up, never on both or on neither.", audit: .skip) { context in
          try context.waitUntil("the onboarding or the Today marker", timeout: 60) { context.exists(Self.onboarding) || context.exists(Self.today) }
        } assertions: { context in
          XCTAssertNotEqual(context.exists(Self.onboarding), context.exists(Self.today), "exactly one of the two first screens is showing")
        }
      ])
  }

  @MainActor
  func testShouldLaunch() throws {
    try Self.launch.run(in: self)
  }
}
