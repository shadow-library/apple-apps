#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeShellFlows: XCTestCase {
    @MainActor
    func testShouldDismissTheProviderSheetOrLeaveItForTheDemo() throws {
      try Flow(
        id: "novelforge.shell.provider-sheet", title: "The provider sheet closes on Not Now and gives way to the demo", app: NovelForgeFlows.app, tags: ["shell"],
        launch: NovelForgeFlows.fresh, devices: [.phone],
        steps: [
          Step("Connect a provider, then choose Not Now", expected: "The sheet closes and the welcome is as it was.") { context in
            try context.tap(LibraryAccessibilityID.welcomeConnect)
            try context.waitFor(ShellAccessibilityID.providerPicker.id)
            try context.tap(ShellAccessibilityID.providerNotNow.id)
            try context.waitForAbsence(ShellAccessibilityID.providerPicker.id)
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.welcomeConnect, because: "nothing was connected")
          },
          Step("Try the demo from the sheet", expected: "The sheet closes and the demo opens.") { context in
            try context.tap(LibraryAccessibilityID.welcomeConnect)
            try context.reveal(ShellAccessibilityID.tryDemo.id)
            try context.tap(ShellAccessibilityID.tryDemo.id)
            try context.waitFor(ShellAccessibilityID.demoBanner.id, timeout: 60)
          } assertions: { context in
            try context.requireAbsent(ShellAccessibilityID.providerPicker.id, because: "the sheet is gone")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldValidateSpendCapsAndManageDiagnosticsFromAISettings() throws {
      try Flow(
        id: "novelforge.shell.settings", title: "AI settings refuse bad caps, and About opens its notices and Share Diagnostics", app: NovelForgeFlows.app, tags: ["shell"],
        launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Enter spend caps", expected: "Zero and a daily cap above the monthly one are refused; valid caps are saved.") { context in
            try context.openNovel()
            try context.tap(ShellAccessibilityID.aiSettingsButton.id)
            try context.waitFor(ShellAccessibilityID.aiSettingsProviderPicker.id)
            try context.requireSpendCapValidation()
          },
          Step("Read the acknowledgements", expected: "About opens the third-party notices and leads back.") { context in
            try context.tap(SettingsAccessibilityID.aiSettingsAbout)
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
