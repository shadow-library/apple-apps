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
          try context.reveal(FolioRow.finding("unclear-dates"))
          try context.reveal(ImportAccessibilityID.outline(0))
          try context.requireAbsent(ImportAccessibilityID.reviewNothing, because: "there are notes in the folder")
        },
        Step("Say how to read the dates", expected: "The files are read again, and nothing is unclear about the dates.") { context in
          try context.reveal(ImportAccessibilityID.dayOrder)
          try context.chooseOption(ImportAccessibilityID.dayOrderOption("day-first"), at: 2, of: ImportAccessibilityID.dayOrder)
          try context.waitUntil("the files to be read again") { context.element(ImportAccessibilityID.reviewImport).isEnabled }
        } assertions: { context in
          // The remark stood between these two rows, and a list has only the rows near the screen.
          for row in [ImportAccessibilityID.dayOrder, ImportAccessibilityID.outline(0)] {
            try context.reveal(row)
            try context.requireAbsent(FolioRow.finding("unclear-dates"), because: "the owner said that the day comes first")
          }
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

  /// A message goes by itself after a while, so the step that opens the pages also takes the import back and brings it in again.
  @MainActor
  func testShouldImportIntoAPlaceOfOnesChoice() throws {
    let projects = Seeded.page("projects")
    try Flow(
      id: "folio.transfer.import-place", title: "Files go where the owner says, are taken back from the message and come in again", app: FolioFlows.app, tags: ["transfer"],
      launch: FolioFlows.workspace, devices: [.phone, .pad, .mac], coverageExemptions: .folio,
      steps: [
        Step("Choose files and a place for them", expected: "The review names the place that was chosen.") { context in
          try context.waitForLaunch()
          try context.openImport()
          try context.press(ImportAccessibilityID.chooseFiles)
          try context.waitFor(ImportAccessibilityID.reviewSummary)
          try context.press(ImportAccessibilityID.place)
          try context.tap(FolioRow.place(projects))
          try context.waitForAbsence(LibraryAccessibilityID.pickerField)
        } assertions: { context in
          try context.requireValue(ImportAccessibilityID.place, containing: "Projects", because: "the pages go into that folder")
        },
        Step("Put them into a folder of their own", expected: "The folder takes the name that is typed.") { context in
          try context.requireSwitch(ImportAccessibilityID.folder, isOn: false, because: "files that were chosen one by one belong to no folder")
          try context.toggle(ImportAccessibilityID.folder)
          try context.reveal(ImportAccessibilityID.folderTitle)
          try context.type("From the Phone", into: ImportAccessibilityID.folderTitle)
        } assertions: { context in
          try context.requireValue(ImportAccessibilityID.folderTitle, "From the Phone", because: "it was typed")
        },
        Step("Import them, take them back and bring them in again", expected: "The pages open, go to the trash and come back, all from the message.") { context in
          try context.pressEnabled(ImportAccessibilityID.reviewImport)
          try context.waitFor(ImportAccessibilityID.doneSummary)
          try context.tap(ImportAccessibilityID.doneOpen)
          try context.tap(ImportAccessibilityID.toastTakeBack)
          try context.requirePresent(PageAccessibilityID.trashBanner, because: "the folder on screen is in the trash")
          try context.tap(ImportAccessibilityID.toastUndo)
        } assertions: { context in
          try context.requireAbsent(PageAccessibilityID.trashBanner, because: "the folder is out of the trash again")
          try context.requireValue(PageAccessibilityID.title, "From the Phone", because: "the folder has the name that was typed")
          try context.requirePresent(FolioRow.breadcrumb(projects), because: "it is inside Projects")
          for name in ["Reading List", "Groceries"] {
            let row = context.row(withPrefix: FolioRow.folderPage(""), naming: name)
            XCTAssertTrue(row.waitForExistence(timeout: FlowContext.defaultTimeout), "\(name) is in the folder")
          }
        },
        Step("Read what was imported", expected: "The to-dos of the text file are to-dos.") { context in
          context.row(withPrefix: FolioRow.folderPage(""), naming: "Reading List").tapOrClick()
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Reading List", because: "the file's heading names the page")
          try context.requireText("The Sea Atlas", because: "the text came along")
          try context.requireCount(2, withPrefix: FolioRow.checks, because: "both lines have a box")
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
          try context.choosePageOption(LibraryAccessibilityID.menuExport, titled: "Export…")
          try context.waitFor(TransferAccessibilityID.exportFormat)
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.exportSummary("pdf"), because: "a format says what it keeps")
          try context.reveal(TransferAccessibilityID.exportContents)
        },
        Step("Make the file", expected: "It is there under the page's title, to save, share or look at.") { context in
          try context.pressEnabled(TransferAccessibilityID.exportConfirm)
        } assertions: { context in
          try context.requireValue(TransferAccessibilityID.exportReady("pdf"), containing: "Trip Plan", because: "the file is named after the page")
          try context.requirePresent(TransferAccessibilityID.exportSave, because: "it can be saved")
          try context.requirePresent(TransferAccessibilityID.exportShare, because: "it can be shared")
          try context.requirePresent(TransferAccessibilityID.exportPreview, because: "a PDF can be looked at here")
          try context.requireAbsent(TransferAccessibilityID.exportFailed, because: "the file was made")
        },
        Step("Save it, then cancel", expected: "The system asks where, and after a Cancel the file still waits.") { context in
          try context.tap(TransferAccessibilityID.exportSave)
          try context.cancelSavePanel()
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.exportReady("pdf"), because: "the file is kept until the sheet closes")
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
}
