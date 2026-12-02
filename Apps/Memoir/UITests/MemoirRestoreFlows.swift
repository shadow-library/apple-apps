import ShadowUITesting
import XCTest

nonisolated final class MemoirRestoreFlows: XCTestCase {
  private static var offer: Flow {
    Flow(
      id: "memoir.data.restore-offer", title: "Restoring an export is offered on a fresh install while sync is inert", app: "Memoir", tags: ["data", "onboarding"],
      launch: UITestLaunch(scenario: "fresh"),
      steps: [
        Step("Open onboarding on an empty vault", expected: "The first step offers to restore an export, with no note that sync is still checking.") { context in
          try context.waitFor(MemoirOnboardingStep.purpose.marker)
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.restoreOfferRestore, because: "sync that never runs here has nothing to bring")
          try context.requireAbsent(OnboardingAccessibilityID.restoreOfferWaitingForSync, because: "inert sync has settled")
        }
      ])
  }

  @MainActor func testShouldOfferRestoreWhileSyncIsInert() throws { try Self.offer.run(in: self) }
}
