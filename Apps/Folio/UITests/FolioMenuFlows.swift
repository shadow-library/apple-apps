import ShadowUITesting
import XCTest

nonisolated final class FolioMenuFlows: XCTestCase {
  @MainActor
  func testShouldDoWhatTheMenusSay() throws {
    let saturday = Seeded.block("trip-plan", "day-2")
    try Flow(
      id: "folio.mac.menus", title: "The Mac's menus act on the page in front, and are disabled without one", app: FolioFlows.app, tags: ["menus"],
      launch: FolioFlows.workspace, devices: [.mac], audit: .skip, coverageExemptions: .folio,
      steps: [
        Step("Read the menus at home", expected: "What needs a page or a caret is disabled.", audit: .skip) { context in
          try context.waitForLaunch()
          context.app.activate()
          for (menu, titles) in Self.needsPage {
            for title in titles { XCTAssertEqual(context.isMenuItemEnabled(title, in: menu), false, "\(menu) > \(title) is disabled without a page") }
          }
          for (menu, titles) in Self.always { for title in titles { XCTAssertEqual(context.isMenuItemEnabled(title, in: menu), true, "\(menu) > \(title) is enabled") } }
        },
        Step("Walk Go by keyboard", expected: "Command-1 to Command-4 open its places in order, and Back goes one back.", audit: .skip) { context in
          for (index, screen) in [FolioScreen.home, .search, .templates, .trash].enumerated() {
            context.pressKey("\(index + 1)")
            try context.requirePresent(context.anchor(of: screen), because: "Command-\(index + 1) opens \(screen.rawValue)")
          }
          context.pressKey("1")
          try context.waitFor(context.anchor(of: .home))
        },
        Step("Choose New Page", expected: "The sheet opens with the caret in the title, and Return makes the page.", audit: .skip) { context in
          context.chooseMenuItem("New Page", in: "File")
          try context.waitFor(LibraryAccessibilityID.newTitle)
          try context.type("Boiler" + FlowContext.returnKey, into: LibraryAccessibilityID.newTitle)
          try context.requireValue(PageAccessibilityID.title, "Boiler", because: "File > New Page makes a page")
        },
        Step("Take a quick note", expected: "Control-Command-N opens an empty page without a question.", audit: .skip) { context in
          context.pressKey("n", [.command, .control])
          try context.waitUntil("an empty page") { context.words(of: context.element(PageAccessibilityID.title)) != "Boiler" }
          try context.type("Call the plumber", into: PageAccessibilityID.title)
          try context.requireValue(PageAccessibilityID.title, "Call the plumber", because: "File > Quick Note makes a page and opens it")
        },
        Step("Read the menus on a page", expected: "The page can be exported, searched and opened in a window of its own.", audit: .skip) { context in
          for (menu, titles) in Self.needsPage where menu != "Format" {
            for title in titles { XCTAssertEqual(context.isMenuItemEnabled(title, in: menu), true, "\(menu) > \(title) is enabled on a page") }
          }
        },
        Step("Use the Format menu", expected: "Duplicate copies the line with the caret, and Turn Into makes a to-do of it.", audit: .skip) { context in
          try context.openPage(Seeded.page("trip-plan"), titled: "Trip Plan")
          try context.reveal(FolioRow.text(saturday))
          context.placeCaret(atEndOf: context.element(FolioRow.text(saturday)))
          try context.waitUntil("the Format menu to be enabled with the caret in a line") { context.isMenuItemEnabled("Duplicate", in: "Format") == true }
          XCTAssertEqual(context.isMenuItemEnabled("Check or Uncheck", in: "Format"), false, "a paragraph has nothing to check")
          context.chooseMenuItem("Duplicate", in: "Format")
          try context.waitUntil("the line twice") { context.pageTexts.count(where: { context.words(of: $0) == "Saturday: walk to the old mill" }) == 2 }
          try context.requireAbsent(BlocksAccessibilityID.part(.check, saturday), because: "it is a paragraph")
          context.placeCaret(atEndOf: context.element(FolioRow.text(saturday)))
          context.pressKey("4", [.command, .option])
          try context.requirePresent(BlocksAccessibilityID.part(.check, saturday), because: "Option-Command-4 makes a to-do of the line")
        },
        Step("Clear formatting", expected: "It is offered once a selected line is bold, and takes that away.", audit: .skip) { context in
          context.placeCaret(atEndOf: context.element(FolioRow.text(saturday)))
          context.pressKey(XCUIKeyboardKey.leftArrow.rawValue, [.command, .shift])
          try context.waitUntil("a plain line to have nothing to clear") { context.isMenuItemEnabled("Clear Formatting", in: "Format") == false }
          context.pressKey("b")
          try context.waitUntil("a bold line to have something to clear") { context.isMenuItemEnabled("Clear Formatting", in: "Format") == true }
          context.chooseMenuItem("Clear Formatting", in: "Format")
          try context.waitUntil("the line to be plain") { context.isMenuItemEnabled("Clear Formatting", in: "Format") == false }
          context.pressKey("z")
          try context.waitUntil("undo to bring the bold back") { context.isMenuItemEnabled("Clear Formatting", in: "Format") == true }
          context.pressKey("\\")
          try context.waitUntil("Command-Backslash to clear it as well") { context.isMenuItemEnabled("Clear Formatting", in: "Format") == false }
        } assertions: { context in
          try context.requirePresent(BlocksAccessibilityID.part(.check, saturday), because: "the line is still a to-do")
        },
        Step("Find in the page", expected: "Command-F opens the find bar.", audit: .skip) { context in
          context.pressKey("f")
          try context.requirePresent(PageAccessibilityID.findField, because: "Command-F looks for words in the page")
          try context.tap(PageAccessibilityID.findClose)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldOpenMoreWindows() throws {
    try Flow(
      id: "folio.mac.windows", title: "A second window, and a page in a window of its own", app: FolioFlows.app, tags: ["menus"], launch: FolioFlows.workspace,
      devices: [.mac], audit: .skip, coverageExemptions: .folio,
      steps: [
        Step("Open a page in a window of its own", expected: "The window has the page and no sidebar.", audit: .skip) { context in
          try context.waitForLaunch()
          context.app.activate()
          try context.openPage(Seeded.page("shopping-list"), titled: "Shopping List")
          let before = context.app.windows.count
          context.chooseMenuItem("Open Page in New Window", in: "File")
          try context.waitUntil("a window more") { context.app.windows.count == before + 1 }
        } assertions: { context in
          let isPageAlone = { (window: XCUIElement) in
            let title = window.descendants(matching: .any).matching(identifier: PageAccessibilityID.title).firstMatch
            // `firstMatch` would look in the other window as well.
            let sidebars = window.descendants(matching: .any).matching(identifier: LibraryAccessibilityID.sidebarPlace("home")).count
            return context.words(of: title) == "Shopping List" && sidebars == 0
          }
          try context.waitUntil("a window with the page and no sidebar") { context.app.windows.allElementsBoundByIndex.contains(where: isPageAlone) }
        },
        Step("Open another window of the workspace", expected: "Shift-Command-N opens it.", audit: .skip) { context in
          let before = context.app.windows.count
          context.pressKey("n", [.command, .shift])
          try context.waitUntil("another window") { context.app.windows.count == before + 1 }
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldMovePagesInAndOutFromTheMenus() throws {
    try Flow(
      id: "folio.mac.transfer-menus", title: "The Mac's menus import, export and print, and lead to the backups and the trash", app: FolioFlows.app, tags: ["menus", "transfer"],
      launch: FolioFlows.workspace, devices: [.mac], audit: .skip, coverageExemptions: .folio + .settingsTabs,
      steps: [
        Step("Import from the File menu", expected: "File > Import… and Shift-Command-I open the import, and Command-Return starts it.") { context in
          try context.waitForLaunch()
          context.app.activate()
          context.chooseMenuItem("Import…", in: "File")
          try context.tap(ImportAccessibilityID.chooseCancel)
          try context.waitForAbsence(ImportAccessibilityID.chooseCancel)
          context.pressKey("i", [.command, .shift])
          try context.press(ImportAccessibilityID.chooseFolder)
          try context.waitFor(ImportAccessibilityID.reviewSummary)
          context.pressKey(FlowContext.returnKey)
          try context.waitFor(ImportAccessibilityID.doneSummary)
          try context.tap(ImportAccessibilityID.doneOpen)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Travel Notes", because: "the folder that was imported opens")
        },
        Step("Export the page from the File menu", expected: "Shift-Command-E exports the page in front.") { context in
          try context.openPage(Seeded.page("trip-plan"), titled: "Trip Plan")
          context.pressKey("e", [.command, .shift])
          try context.chooseFormat("html", among: ["pdf", "markdown", "html", "pages"])
          try context.makeFile("html", named: "Trip Plan.html")
          try context.requireFinishedFile(canBeShown: true)
          try context.closeExport()
        },
        Step("Export the workspace from the File menu", expected: "File > Export Workspace… makes a file of all databases.") { context in
          context.chooseMenuItem("Export Workspace…", in: "File")
          try context.chooseFormat("csv", among: FolioExports.Subject.workspace.kinds)
          try context.makeFile("csv", named: "Willow House.zip")
          try context.requireFinishedFile(canBeShown: false)
          try context.closeExport()
        },
        Step("Print the page", expected: "Command-P asks how, makes the pages ready and goes on to the print panel by itself.") { context in
          context.pressKey("p")
          try context.reveal(TransferAccessibilityID.exportPaper)
          try context.requireAbsent(TransferAccessibilityID.exportFormat, because: "printing is no choice of formats")
          try context.pressEnabled(TransferAccessibilityID.exportConfirm)
          try context.requireValue(TransferAccessibilityID.exportPrintPanel, "1", because: "the owner asked to print, not for a file")
          try context.requireAbsent(TransferAccessibilityID.exportPrintFailed, because: "the system takes the file")
          try context.closeExport()
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Trip Plan", because: "the page is in front as before")
        },
        Step("Open the trash from the Go menu and empty it", expected: "Go > Trash opens it, and it is emptied after a question.") { context in
          context.chooseMenuItem("Trash", in: "Go")
          try context.pressEnabled(LibraryAccessibilityID.trashEmpty)
          try context.tap(LibraryAccessibilityID.trashEmptyConfirm)
        } assertions: { context in
          try context.requirePresent(LibraryAccessibilityID.trashNothing, because: "the only page in it is gone")
        },
        Step("Open the backups by keyboard", expected: "Command-Comma opens the settings, whose data page leads to the backups.") { context in
          try context.openBackups()
          try context.backUpByHand()
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.backupsSave, because: "the backup waits to be saved")
        },
      ]
    ).run(in: self)
  }

  private static let needsPage: [(String, [String])] = [
    ("File", ["Open Page in New Window", "Export Page…", "Print…"]), ("Edit", ["Find in Page…", "Find Next", "Find Previous"]),
    ("Format", ["Bold", "Clear Formatting", "Indent", "Duplicate"]),
  ]
  private static let always: [(String, [String])] = [
    ("File", ["New Page", "Quick Note", "New from Template…", "New Window", "Open Quickly…", "Import…", "Export Workspace…"]), ("Edit", ["Search Workspace"]),
    ("Go", ["Home", "Search", "Templates", "Trash"]),
  ]
}

extension FlowContext {
  /// Nil when the menu has no such item.
  fileprivate func isMenuItemEnabled(_ title: String, in menu: String) -> Bool? {
    let item = app.menuBars.menuBarItems[menu]
    item.tapOrClick()
    defer { app.typeKey(.escape, modifierFlags: []) }
    let found = item.menus.menuItems[title].firstMatch
    return found.waitForExistence(timeout: 5) ? found.isEnabled : nil
  }

  fileprivate func chooseMenuItem(_ title: String, in menu: String) {
    let item = app.menuBars.menuBarItems[menu]
    item.tapOrClick()
    item.menus.menuItems[title].firstMatch.tapOrClick()
  }
}
