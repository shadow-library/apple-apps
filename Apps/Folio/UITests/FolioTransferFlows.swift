import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class FolioTransferFlows: XCTestCase {
  /// The files are the app's own under a UI test (`FolioUITestImportSource`), since no flow can drive the system's picker.
  @MainActor
  func testShouldImportAFolderOfNotes() throws {
    try Flow(
      id: "folio.transfer.import-folder", title: "A folder of notes is looked through, imported and opened", app: FolioFlows.app, tags: ["transfer"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Choose the folder", expected: "The review says what it holds, before anything is added.") { context in
          try context.waitForLaunch()
          try context.openImport()
          try context.press(ImportAccessibilityID.chooseFolder)
          try context.waitFor(ImportAccessibilityID.reviewSummary)
        } assertions: { context in
          try context.requirePresent(ImportAccessibilityID.place, because: "the owner chooses where it goes")
          try context.reveal(ImportAccessibilityID.dayOrder)
          try context.reveal(ImportAccessibilityID.outline(0))
          try context.requireAbsent(ImportAccessibilityID.reviewNothing, because: "there are notes in the folder")
        },
        Step("Import it", expected: "The import ends and says what was added.") { context in
          try context.pressEnabled(ImportAccessibilityID.reviewImport)
          try context.waitFor(ImportAccessibilityID.doneSummary)
        } assertions: { context in
          try context.requirePresent(ImportAccessibilityID.undo, because: "an import can be taken back")
        },
        Step("Open it", expected: "The folder lists its notes and its table.") { context in
          try context.tap(ImportAccessibilityID.doneOpen)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Travel Notes", because: "the folder keeps its name")
          for name in ["Lisbon", "Packing", "Costs"] {
            let row = context.row(withPrefix: FolioRow.folderPage(""), naming: name)
            XCTAssertTrue(row.waitForExistence(timeout: FlowContext.defaultTimeout), "\(name) is in the folder")
          }
        },
        Step("Read a note", expected: "Its text is there.") { context in
          context.row(withPrefix: FolioRow.folderPage(""), naming: "Lisbon").tapOrClick()
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Lisbon", because: "the note names itself")
          try context.requireText("What goes into the bag is in", because: "the note's text came along")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldTakeAnImportBack() throws {
    let imported = { (context: FlowContext) in context.row(withPrefix: FolioRow.outline(""), naming: "Groceries") }
    try Flow(
      id: "folio.transfer.import-undo", title: "Files are imported and taken back", app: FolioFlows.app, tags: ["transfer"], launch: FolioFlows.empty,
      coverageExemptions: .folio,
      steps: [
        Step("Import two files", expected: "A page and a database are added.") { context in
          try context.waitForLaunch()
          try context.openImport()
          try context.press(ImportAccessibilityID.chooseFiles)
          try context.waitFor(ImportAccessibilityID.reviewSummary)
          try context.pressEnabled(ImportAccessibilityID.reviewImport)
          try context.waitFor(ImportAccessibilityID.doneSummary)
        },
        Step("Take the import back", expected: "The pages leave the list and wait in the trash.") { context in
          try context.press(ImportAccessibilityID.undo)
          try context.waitForAbsence(ImportAccessibilityID.doneSummary)
        } assertions: { context in
          try context.open(.home)
          try context.waitUntil("the imported table to be gone from the list", timeout: FlowContext.negativeTimeout) { !imported(context).exists }
          try context.open(.trash)
          let row = context.row(withPrefix: FolioRow.trash(""), naming: "Groceries")
          XCTAssertTrue(row.waitForExistence(timeout: FlowContext.defaultTimeout), "what was imported can still be found in the trash")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldExportAPageAsAPDF() throws {
    try Flow(
      id: "folio.transfer.export", title: "A page becomes a PDF to save, share or look at", app: FolioFlows.app, tags: ["transfer"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Export the page on screen", expected: "The sheet offers the formats, a PDF first, and says what goes into it.") { context in
          try context.waitForLaunch()
          try context.openPage(Seeded.page("trip-plan"), titled: "Trip Plan")
          try context.choosePageOption(LibraryAccessibilityID.menuExport)
          try context.waitFor(TransferAccessibilityID.exportFormat)
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.exportSummary, because: "a format says what it keeps")
          try context.reveal(TransferAccessibilityID.exportContents)
        },
        Step("Make the file", expected: "It is there under the page's title, to save, share or look at.") { context in
          try context.pressEnabled(TransferAccessibilityID.exportConfirm)
        } assertions: { context in
          try context.requireValue(TransferAccessibilityID.exportReady, containing: "Trip Plan", because: "the file is named after the page")
          try context.requirePresent(TransferAccessibilityID.exportSave, because: "it can be saved")
          try context.requirePresent(TransferAccessibilityID.exportShare, because: "it can be shared")
          try context.requirePresent(TransferAccessibilityID.exportPreview, because: "a PDF can be looked at here")
          try context.requireAbsent(TransferAccessibilityID.exportFailed, because: "the file was made")
        },
        Step("Save it, then cancel", expected: "The system asks where, and after a Cancel the file still waits.") { context in
          try context.tap(TransferAccessibilityID.exportSave)
          try context.cancelSavePanel()
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.exportReady, because: "the file is kept until the sheet closes")
          try context.requireAbsent(TransferAccessibilityID.exportSaveFailed, because: "a cancelled save is no failure")
        },
        Step("Close the sheet", expected: "The page is on screen as it was.") { context in
          try context.tap(TransferAccessibilityID.exportDone)
          try context.waitForAbsence(TransferAccessibilityID.exportDone)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Trip Plan", because: "an export changes nothing")
        },
      ]
    ).run(in: self)
  }

  /// On disk, since only a workspace that is on disk is backed up by itself.
  @MainActor
  func testShouldMakeListAndDeleteBackups() throws {
    let listed = "folio.transfer.backups.backup.row."
    let daily = Captured()
    try Flow(
      id: "folio.transfer.backups", title: "A backup is made by hand, and the daily one is listed, looked into and deleted", app: FolioFlows.app, tags: ["transfer"],
      launch: FolioFlows.launch("workspace", vault: .disk), coverageExemptions: .folio + .settingsTabs,
      steps: [
        Step("Open the backups", expected: "The one this device made today by itself is listed.") { context in
          try context.waitForLaunch()
          try context.openSettingsPage("data")
          try context.press(SettingsAccessibilityID.link("backups"))
          try context.waitFor(TransferAccessibilityID.backupsBackUp)
        } assertions: { context in
          try context.requireCount(1, withPrefix: listed, because: "a device makes one backup a day")
          daily.text = String(context.first(withPrefix: listed).identifier.dropFirst(listed.count))
        },
        Step("Back up now", expected: "The system asks where to keep the file, and after a Cancel it still waits to be saved or shared.") { context in
          try context.press(TransferAccessibilityID.backupsBackUp)
          try context.cancelSavePanel()
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.backupsReady, because: "the file was made")
          try context.requirePresent(TransferAccessibilityID.backupsShare, because: "it can be shared")
          try context.requireAbsent(TransferAccessibilityID.backupsSaveFailed, because: "a cancelled save is no failure")
        },
        Step("Look into the daily backup", expected: "It says what it holds before anything is restored.") { context in
          try context.press(TransferAccessibilityID.backupMenu(daily.text))
          try context.chooseItem(TransferAccessibilityID.backupRestore(daily.text))
          try context.waitFor(TransferAccessibilityID.contentsDate)
          try context.tap(TransferAccessibilityID.restoreCancel)
        } assertions: { context in
          try context.requireAbsent(TransferAccessibilityID.contentsDate, because: "Cancel restores nothing")
        },
        Step("Delete it", expected: "The list is empty.") { context in
          try context.press(TransferAccessibilityID.backupMenu(daily.text))
          try context.chooseItem(TransferAccessibilityID.backupDelete(daily.text))
          try context.tap(TransferAccessibilityID.backupsDeleteConfirm)
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.backupsEmpty, because: "the only backup is deleted")
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  /// The system's save panel, which the app cannot identify: a sheet of the window on the Mac and the document picker on iOS.
  fileprivate func cancelSavePanel(file: StaticString = #filePath, line: UInt = #line) throws {
    let cancel = device.choose(phone: app.navigationBars.buttons["Cancel"], mac: app.sheets.buttons["Cancel"]).firstMatch
    guard cancel.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("The system's save panel did not open", file: file, line: line) }
    cancel.tapOrClick()
    try waitUntil("the system's save panel to close", file: file, line: line) { !cancel.exists }
  }

  /// On an iPhone the button that makes a page offers the import when it is held; the start page of an iPad and a Mac has a button for it.
  fileprivate func openImport(file: StaticString = #filePath, line: UInt = #line) throws {
    try open(.home, file: file, line: line)
    if isPhone {
      try openMenu(of: LibraryAccessibilityID.sidebarNew, file: file, line: line)
      try chooseItem(LibraryAccessibilityID.newMenuImport, file: file, line: line)
    } else {
      try press(LibraryAccessibilityID.homeImport, file: file, line: line)
    }
    try waitFor(ImportAccessibilityID.chooseFolder, file: file, line: line)
  }
}
