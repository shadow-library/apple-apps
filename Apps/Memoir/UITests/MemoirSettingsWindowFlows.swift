import ShadowUITesting
import XCTest

nonisolated final class MemoirSettingsWindowFlows: XCTestCase {
  @MainActor
  func testShouldTitleTheSettingsWindowSettingOnEveryTab() throws {
    try Flow(
      id: "memoir.settings.window-title", title: "The Settings window keeps its title on every tab", app: "Memoir", tags: ["settings"],
      launch: UITestLaunch(scenario: "money-history"),
      steps: [
        Step("Open Settings", expected: "On the Mac the window is titled Settings and has Features, AI, Sync and About tabs.", audit: .skip) { context in
          guard context.device.kind == .mac else { return }
          context.app.typeKey(",", modifierFlags: .command)
          try context.requirePresent(SettingsAccessibilityID.windowTabFeatures, because: "the Settings window has a Features tab")
          try context.requirePresent(SettingsAccessibilityID.windowTabAbout, because: "the Settings window has an About tab")
        } assertions: { context in
          guard context.device.kind == .mac else { return }
          for tab in [
            SettingsAccessibilityID.windowTabAi, SettingsAccessibilityID.windowTabSync, SettingsAccessibilityID.windowTabAbout, SettingsAccessibilityID.windowTabFeatures,
          ] {
            try context.tap(tab)
            XCTAssertTrue(context.app.windows["Settings"].waitForExistence(timeout: 5), "the window is titled Settings after opening \(tab)")
          }
        }
      ]
    ).run(in: self)
  }
}
