#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeSettingsFlows: XCTestCase {
    @MainActor
    func testShouldOpenAISettingsAboutAndSaveDiagnostics() throws {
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
    func testShouldReachSettingsFromAnEmptyLibrary() throws {
      try Flow(
        id: "novelforge.settings.library", title: "Settings opens from a library without a novel (NF-036)", app: NovelForgeFlows.app, tags: ["settings", "library"],
        launch: NovelForgeFlows.fresh, devices: [.phone, .pad],
        steps: [
          Step("Pass the welcome", expected: "The empty library has Settings in its bar.") { context in
            try context.tap(LibraryAccessibilityID.welcomeContinue)
            try context.waitFor(LibraryAccessibilityID.sidebarSettings)
          },
          Step("Open Settings", expected: "Settings lists AI, sync, devices and About by name.") { context in
            try context.tap(LibraryAccessibilityID.sidebarSettings)
            try context.waitFor(SettingsAccessibilityID.settingsAI)
          } assertions: { context in
            try context.requirePresent(SettingsAccessibilityID.settingsSync, because: "sync is set up without a novel")
            try context.requirePresent(SettingsAccessibilityID.settingsAbout, because: "About is reached without a novel")
          },
          Step("Open the AI settings, then come back", expected: "The provider picker shows, and Back returns to Settings.") { context in
            try context.tap(SettingsAccessibilityID.settingsAI)
            try context.waitFor(ShellAccessibilityID.aiSettingsProviderPicker.id)
            try context.goBack()
          },
          Step("Close it", expected: "The library shows again.") { context in
            try context.tap(SettingsAccessibilityID.settingsDone)
            try context.waitForAbsence(SettingsAccessibilityID.settingsAI)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldExportTheNovelPackageFromTheOverview() throws {
      try Flow(
        id: "novelforge.export.package", title: "The overview exports the .shadownovel package through the system's save sheet", app: NovelForgeFlows.app,
        tags: ["export"], launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open the overview", expected: "More leads to the overview, which offers Export.") { context in
            try context.openNovel()
            try context.tap(NavigationAccessibilityID.compactMore)
            try context.tap(NavigationAccessibilityID.compactMoreOverview)
            try context.waitFor(ExportAccessibilityID.menu)
          },
          Step("Choose the package", expected: "Export offers the manuscript and the package; the package first says how many chapters it holds and offers the drafts.") {
            context in
            try context.tap(ExportAccessibilityID.menu)
            try context.waitFor(ExportAccessibilityID.manuscript)
            try context.tap(ExportAccessibilityID.package)
            try context.waitFor(ExportAccessibilityID.optionsCount)
          } assertions: { context in
            try context.requirePresent(ExportAccessibilityID.optionsDrafts, because: "the drafted chapter can be left out")
          },
          Step("Export it", expected: "The system's save sheet opens once the options have closed; a swipe closes it.") { context in
            try context.confirmSheet(ExportAccessibilityID.optionsConfirm)
            try context.dismissSystemSaveSheet()
          } assertions: { context in
            try context.waitUntil("Export to be offered again") { context.element(ExportAccessibilityID.menu).isHittable }
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldExportAProjectAndRefuseToImportItTwice() throws {
      try Flow(
        id: "novelforge.export.project", title: "A project archive is exported, and importing it beside its novel is refused", app: NovelForgeFlows.app,
        tags: ["export", "import"], launch: NovelForgeFlows.drafted, devices: [.phone, .pad],
        steps: [
          Step("Open the overview", expected: "The overview offers Export.") { context in
            try context.openOverview()
            try context.waitFor(ExportAccessibilityID.menu)
          },
          Step("Export the project", expected: "The archive goes straight to the system's save sheet, which a swipe closes.") { context in
            try context.tap(ExportAccessibilityID.menu)
            try context.tap(ExportAccessibilityID.project)
            try context.dismissSystemSaveSheet()
          },
          Step("Import the same project", expected: "The library says it already holds the project and asks nothing.") { context in
            try context.returnToLibrary()
            try context.tap(ExportAccessibilityID.importButton)
            try context.waitFor(ExportAccessibilityID.importAlertOK)
          } assertions: { context in
            try context.requireAbsent(ExportAccessibilityID.importConfirm, because: "a project already here is refused before the question")
            try context.tap(ExportAccessibilityID.importAlertOK)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldImportAnExportedProjectIntoAnotherLibrary() throws {
      try Flow(
        id: "novelforge.import.project", title: "An exported project is imported into an empty library and opens (NF-014)", app: NovelForgeFlows.app,
        tags: ["import", "library"], launch: NovelForgeFlows.fresh, devices: [.phone, .pad],
        steps: [
          Step("Reach the empty library", expected: "The library offers Import Project.") { context in
            try context.tap(LibraryAccessibilityID.welcomeContinue)
            try context.waitFor(ExportAccessibilityID.importButton)
          },
          Step("Choose the project, then cancel", expected: "The question names the project; Cancel adds nothing.") { context in
            try context.tap(ExportAccessibilityID.importButton)
            try context.waitFor(ExportAccessibilityID.importConfirm)
            try context.tap(ExportAccessibilityID.importCancel)
            try context.waitForAbsence(ExportAccessibilityID.importConfirm)
          } assertions: { context in
            guard !context.first(withPrefix: NovelForgeFlows.novelRowPrefix).exists else { throw FlowExpectationFailure("Cancel imported the project") }
          },
          Step("Import it", expected: "The novel is in the library with its chapter.") { context in
            try context.tap(ExportAccessibilityID.importButton)
            try context.tap(ExportAccessibilityID.importConfirm)
            try context.waitForAbsence(ExportAccessibilityID.importConfirm)
          } assertions: { context in
            try context.requireAbsent(ExportAccessibilityID.importAlertOK, because: "the import did not fail")
            try context.showImportedNovel()
          },
        ]
      ).run(in: self)
    }
  }
#endif
