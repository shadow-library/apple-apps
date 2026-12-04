import ShadowCore
import ShadowUITesting
import XCTest

#if os(iOS)
  nonisolated final class MemoirShellFlows: XCTestCase {
    @MainActor
    func testShouldValidateSpendCapsAndManageDiagnosticsFromSettings() throws {
      try Flow(
        id: "memoir.shell.settings", title: "AI settings refuse bad caps, and About opens its notices and Share Diagnostics", app: "Memoir", tags: ["shell"],
        launch: UITestLaunch(scenario: "everything-default"), devices: [.phone],
        steps: [
          Step("Enter spend caps", expected: "Zero and a daily cap above the monthly one are refused; valid caps are saved.") { context in
            try context.openSettings()
            try context.press(SettingsAccessibilityID.rootAi)
            try context.waitFor(ShellAccessibilityID.aiSettingsProviderPicker.id)
            try context.requireSpendCapValidation()
          },
          Step("Read the acknowledgements", expected: "About opens the third-party notices and leads back.") { context in
            try context.leavePushedScreen()
            try context.press(SettingsAccessibilityID.rootAbout)
            try context.openAcknowledgementsAndReturn()
          },
          Step("Prepare, save and clear diagnostics", expected: "Share is offered (its sheet is not opened), the save sheet closes back to the archive, and Clear removes it.") {
            context in
            try context.prepareSaveAndClearDiagnostics()
          },
        ]
      ).run(in: self)
    }
  }
#endif
