#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeSettingsFlows: XCTestCase {
    @MainActor
    func testShouldOpenAISettingsAboutAndSaveDiagnostics() throws {
      try NovelForgeFlows.requirePhone()
      try Flow(
        id: "novelforge.settings.diagnostics", title: "AI settings lead to About and a saved diagnostics archive (QA-001)", app: NovelForgeFlows.app,
        tags: ["settings"], launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open AI settings from the chat", expected: "The AI settings sheet shows the provider picker and the way to sync.") { context in
            try context.openNovel()
            try context.tap(ShellAccessibilityID.aiSettingsButton.id)
            try context.waitFor(ShellAccessibilityID.aiSettingsProviderPicker.id)
          } assertions: { context in
            try context.requirePresent(ShellAccessibilityID.aiSettingsSyncLink.id, because: "AI settings lead to sync")
            try context.requirePresent(SettingsAccessibilityID.aiSettingsDevices, because: "the owner's library offers Devices and Worker")
          },
          Step("Open About", expected: "About offers Share Diagnostics.") { context in
            try context.tap(SettingsAccessibilityID.aiSettingsAbout)
            try context.reveal(ShellAccessibilityID.aboutDiagnostics.id)
          },
          Step("Prepare diagnostics", expected: "The archive is prepared, with Save and Share.") { context in
            try context.tap(ShellAccessibilityID.aboutDiagnostics.id)
            try context.tap(ShellAccessibilityID.diagnosticsPrepare.id)
            try context.waitFor(ShellAccessibilityID.diagnosticsReady.id)
          } assertions: { context in
            try context.requirePresent(ShellAccessibilityID.diagnosticsShare.id, because: "the archive can be shared")
          },
          Step("Save the archive", expected: "The system's save sheet opens over the app, which keeps running, and cancelling it returns to the archive.") { context in
            try context.tap(ShellAccessibilityID.diagnosticsSave.id)
            try context.dismissSystemSaveSheet()
          } assertions: { context in
            try context.requirePresent(ShellAccessibilityID.diagnosticsReady.id, because: "the app is still running with the archive prepared")
            try context.requireAbsent(ShellAccessibilityID.diagnosticsSaveFailure.id, because: "a cancelled save is no failure")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldExportTheNovelPackageFromTheOverview() throws {
      try NovelForgeFlows.requirePhone()
      try Flow(
        id: "novelforge.export.package", title: "The overview exports the .novel package through the system's save sheet", app: NovelForgeFlows.app,
        tags: ["export"], launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open the overview", expected: "More leads to the overview, which offers Export.") { context in
            try context.openNovel()
            try context.tap(NavigationAccessibilityID.compactMore)
            try context.tap(NavigationAccessibilityID.compactMoreOverview)
            try context.waitFor(ExportAccessibilityID.menu)
          },
          Step("Export the package", expected: "Export offers the manuscript and the package; the package opens the system's save sheet, which a swipe closes.") {
            context in
            try context.tap(ExportAccessibilityID.menu)
            try context.waitFor(ExportAccessibilityID.manuscript)
            try context.tap(ExportAccessibilityID.package)
            try context.dismissSystemSaveSheet()
          } assertions: { context in
            try context.waitUntil("Export to be offered again") { context.element(ExportAccessibilityID.menu).isHittable }
          },
        ]
      ).run(in: self)
    }
  }
#endif
