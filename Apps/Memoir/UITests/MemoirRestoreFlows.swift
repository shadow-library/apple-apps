import ShadowUITesting
import XCTest

nonisolated final class MemoirRestoreFlows: XCTestCase {
  private static var offer: Flow {
    Flow(
      id: "memoir.data.restore-offer", title: "Restoring an export is offered on a fresh install while sync is inert", app: "Memoir", tags: ["data", "onboarding"],
      launch: UITestLaunch(scenario: "fresh"),
      steps: [
        Step("Open onboarding on an empty vault", expected: "The welcome offers to restore an export, with no note that sync is still checking.") { context in
          try context.waitFor(OnboardingAccessibilityID.welcomeTitle)
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.welcomeRestore, because: "sync that never runs here has nothing to bring")
          try context.requireAbsent(OnboardingAccessibilityID.welcomeRestoreWaiting, because: "inert sync has settled")
        }
      ])
  }

  @MainActor func testShouldOfferRestoreWhileSyncIsInert() throws { try Self.offer.run(in: self) }
}
