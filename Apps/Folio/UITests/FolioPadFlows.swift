import ShadowUITesting
import XCTest

nonisolated final class FolioPadFlows: XCTestCase {
  @MainActor
  func testShouldWalkTheSidebarInPortrait() throws {
    try Self.sidebar(.portrait).run(in: self)
  }

  @MainActor
  func testShouldWalkTheSidebarInLandscape() throws {
    try Self.sidebar(.landscape).run(in: self)
  }

  @MainActor
  func testShouldMovePagesInAndOutInPortrait() throws {
    try Self.transfer(.portrait).run(in: self)
  }

  @MainActor
  func testShouldMovePagesInAndOutInLandscape() throws {
    try Self.transfer(.landscape).run(in: self)
  }

  @MainActor
  func testShouldBackUpRestoreAndEmptyTheTrashInPortrait() throws {
    try Self.upkeep(.portrait).run(in: self)
  }

  @MainActor
  func testShouldBackUpRestoreAndEmptyTheTrashInLandscape() throws {
    try Self.upkeep(.landscape).run(in: self)
  }

  /// The split view's own toggle carries no identifier.
  private static let systemSidebarToggle: [CoverageExemption] = [.label("Hide Sidebar"), .label("Show Sidebar")]

  @MainActor
  private static func sidebar(_ orientation: UITestOrientation) -> Flow {
    Flow(
      id: "folio.pad.sidebar-\(orientation.rawValue)", title: "The iPad's sidebar reaches every place and page (\(orientation.rawValue))", app: FolioFlows.app,
      tags: ["pad", "smoke"], launch: FolioFlows.workspace, devices: [.pad], orientation: orientation, coverageExemptions: .folio + systemSidebarToggle,
      steps: FolioTour.places + [
        Step("Open a page of the tag, then the trash", expected: "The trash takes the place of the tag and the page on it, and lists its page.") { context in
          context.uncover()
          try context.press(FolioRow.taggedPage(Seeded.page("plant-list")))
          try context.requireValue(PageAccessibilityID.title, "Plant List", because: "the page opens on the tag")
          try context.open(.trash)
        } assertions: { context in
          try context.requirePresent(FolioRow.trash(Seeded.page("old-ideas")), because: "a screen loads also when it replaces one with a page on it")
        },
        Step("Open the page in the trash, then Home", expected: "Home lists its favorites.") { context in
          try context.press(FolioRow.trash(Seeded.page("old-ideas")))
          try context.requireValue(PageAccessibilityID.title, "Old Ideas", because: "a page in the trash can be read")
          try context.open(.home)
        } assertions: { context in
          try context.requirePresent(LibraryAccessibilityID.homeNewPage, because: "Home loads in the same way")
        },
        Step("Open a page", expected: "Its text fits beside the sidebar.") { context in
          try context.openPage(Seeded.page("trip-plan"), titled: "Trip Plan")
        } assertions: { context in
          try context.requireInsideWindow(PageAccessibilityID.title)
          try context.requireInsideWindow(FolioRow.text(Seeded.block("trip-plan", "day-1")))
          try context.requireInsideWindow(PageAccessibilityID.options)
        },
        Step("Open a database", expected: "Its bar and its first column fit beside the sidebar.") { context in
          try context.openTasks()
        } assertions: { context in
          try context.requireInsideWindow(DatabaseAccessibilityID.newRow)
          try context.requireInsideWindow(FolioRow.cell("order-plants"))
        },
      ])
  }

  @MainActor
  private static func transfer(_ orientation: UITestOrientation) -> Flow {
    Flow(
      id: "folio.pad.transfer-\(orientation.rawValue)", title: "Pages come in and go out beside the iPad's sidebar (\(orientation.rawValue))", app: FolioFlows.app,
      tags: ["pad", "transfer"], launch: FolioFlows.workspace, devices: [.pad], orientation: orientation, coverageExemptions: .folio + systemSidebarToggle,
      steps: [
        Step("Import a folder from the start page", expected: "The review fits its sheet, and says where the pages go and how they are read.") { context in
          try context.waitForLaunch()
          try context.openImport()
          try context.press(ImportAccessibilityID.chooseFolder)
          try context.waitFor(ImportAccessibilityID.reviewSummary)
        } assertions: { context in
          for control in [ImportAccessibilityID.reviewSummary, ImportAccessibilityID.place, ImportAccessibilityID.reviewImport, ImportAccessibilityID.reviewCancel] {
            try context.requireInsideWindow(control)
          }
        },
        Step("Import and open it", expected: "The folder opens in the detail, and the sidebar lists it.") { context in
          try context.pressEnabled(ImportAccessibilityID.reviewImport)
          try context.waitFor(ImportAccessibilityID.doneSummary)
          try context.tap(ImportAccessibilityID.doneOpen)
          try context.requireValue(PageAccessibilityID.title, "Travel Notes", because: "the folder keeps its name")
        } assertions: { context in
          try context.requireInsideWindow(PageAccessibilityID.title)
          try context.showSidebar()
          let row = context.row(withPrefix: FolioRow.outline(""), naming: "Travel Notes")
          XCTAssertTrue(row.waitForExistence(timeout: FlowContext.defaultTimeout), "the folder is in the sidebar")
        },
        Step("Export a database as a table", expected: "The format is chosen from a menu, and the file fits the sheet.") { context in
          try context.openTasks()
          try context.choosePageOption(LibraryAccessibilityID.menuExport, titled: "Export…")
          try context.chooseFormat("csv", among: FolioExports.Subject.database.kinds)
          try context.makeFile("csv", named: "Tasks.csv")
        } assertions: { context in
          try context.requireFinishedFile(canBeShown: true)
          for control in [TransferAccessibilityID.exportSave, TransferAccessibilityID.exportShare, TransferAccessibilityID.exportPreview, TransferAccessibilityID.exportDone] {
            try context.requireInsideWindow(control)
          }
        },
        Step("Save it, then cancel", expected: "The system asks where, and after a Cancel the file still waits.") { context in
          try context.tap(TransferAccessibilityID.exportSave)
          try context.cancelSavePanel()
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.exportReady("csv"), because: "the file is kept until the sheet closes")
        },
        FolioExports.close { context in
          try context.requireInsideWindow(FolioRow.cell("order-plants"))
        },
      ])
  }

  @MainActor
  private static func upkeep(_ orientation: UITestOrientation) -> Flow {
    Flow(
      id: "folio.pad.upkeep-\(orientation.rawValue)", title: "Backups, a restore and the trash beside the iPad's sidebar (\(orientation.rawValue))", app: FolioFlows.app,
      tags: ["pad", "transfer"], launch: FolioFlows.workspace, devices: [.pad], orientation: orientation, coverageExemptions: .folio + systemSidebarToggle,
      steps: FolioBackups.restoringACopy + FolioTrash.emptying)
  }
}
