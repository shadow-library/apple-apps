import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class FolioEditorFlows: XCTestCase {
  @MainActor
  func testShouldWriteAPageAndKeepItOverARelaunch() throws {
    let page = Captured()
    try Flow(
      id: "folio.editor.write", title: "A page is made, written and still there after a relaunch", app: FolioFlows.app, tags: ["smoke", "editor"],
      launch: FolioFlows.launch("empty", vault: .disk), coverageExemptions: .folio,
      steps: [
        Step("Make a page", expected: "Its title is typed first, and Return opens it.") { context in
          try context.waitForLaunch()
          try context.newPage(titled: "Packing")
        } assertions: { context in
          try context.requirePresent(PageAccessibilityID.startWriting, because: "an empty page offers ways to begin")
        },
        Step("Write two lines", expected: "Return begins another block.") { context in
          try context.tap(PageAccessibilityID.startWriting)
          try context.waitUntil("a block to write in") { !context.pageTexts.isEmpty }
          context.write("For the lake" + FlowContext.returnKey)
          context.write("Leave on Friday" + FlowContext.returnKey)
        } assertions: { context in
          try context.requireText("For the lake", because: "the first line is a block")
          try context.requireText("Leave on Friday", because: "the second line is a block")
          XCTAssertFalse(context.words(of: context.text(reading: "For the lake")).contains("Leave"), "the two lines are two blocks")
        },
        Step("Type a Markdown sign", expected: "Two brackets and a space make the line a to-do.") { context in
          context.write("[] Towels")
        } assertions: { context in
          try context.requireText("Towels", because: "the sign goes and the words stay")
          try context.requireNoText("[]", because: "the sign became the box")
          try context.requireCount(1, withPrefix: FolioRow.checks, because: "the line has a box")
        },
        Step("Leave and relaunch", expected: "The page is in the list and holds what was written.") { context in
          try context.open(.home)
          let row = context.row(withPrefix: FolioRow.outline(""), naming: "Packing")
          try context.waitUntil("the page in the list") { row.exists }
          page.text = String(row.identifier.dropFirst(FolioRow.outline("").count))
          try context.openPage(page.text, titled: "Packing")
          try context.requireText("Towels", because: "the page was saved when it was left")
          try context.open(.home)
          try context.relaunch()
          try context.waitForLaunch()
          try context.openPage(page.text, titled: "Packing")
        } assertions: { context in
          for words in ["For the lake", "Leave on Friday", "Towels"] { try context.requireText(words, because: "a relaunch keeps the page") }
          try context.requireCount(1, withPrefix: FolioRow.checks, because: "the to-do is still one")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldInsertBlocksAndTakeThemBack() throws {
    let state = Captured()
    try Flow(
      id: "folio.editor.blocks", title: "The slash menu inserts a to-do and a table, and undo takes a step back", app: FolioFlows.app, tags: ["editor"],
      launch: FolioFlows.empty, coverageExemptions: .folio,
      steps: [
        Step("Insert a to-do", expected: "Choosing it in the slash menu gives the line a box.") { context in
          try context.waitForLaunch()
          try context.newPage(titled: "Errands")
          try context.tap(PageAccessibilityID.startWriting)
          try context.waitUntil("a block to write in") { !context.pageTexts.isEmpty }
          try context.chooseSlashCommand("todo")
          try context.waitUntil("a box") { !context.identifiers(withPrefix: FolioRow.checks).isEmpty }
          context.write("Buy stamps")
        } assertions: { context in
          try context.requireText("Buy stamps", because: "the caret stayed in the to-do")
          try context.requireNoText("/todo", because: "the command's words are gone")
        },
        Step("Check it, take that back and do it again", expected: "Undo clears the box and redo checks it.") { context in
          let box = context.first(withPrefix: FolioRow.checks)
          state.text = box.textValue ?? ""
          box.tapOrClick()
          try context.waitUntil("the box to change") { box.textValue != state.text }
          let checked = box.textValue
          try context.undo()
          try context.waitUntil("undo to clear the box") { box.textValue == state.text }
          try context.redo()
          try context.waitUntil("redo to check the box") { box.textValue == checked }
        } assertions: { context in
          try context.requireText("Buy stamps", because: "only the box was taken back")
        },
        Step("Insert a table", expected: "A table of three rows and three columns takes the caret in its first cell.") { context in
          context.placeCaret(atEndOf: context.text(reading: "Buy stamps"))
          // The first Return makes another to-do, and the second, in one that is empty, ends the list.
          context.write(FlowContext.returnKey + FlowContext.returnKey)
          try context.chooseSlashCommand("table")
          try context.waitUntil("a table") { !context.identifiers(withPrefix: FolioRow.tables).isEmpty }
          context.write("Shop")
        } assertions: { context in
          try context.requireCount(9, withPrefix: FolioRow.tableCells, because: "a new table is three by three")
          try context.waitUntil("the first cell to hold what was typed") {
            context.identifiers(withPrefix: FolioRow.tableCells).first.map { context.words(of: $0) == "Shop" } ?? false
          }
        },
      ]
    ).run(in: self)
  }

  #if os(iOS)
    /// The Mac formats from its menu, in the flow of its menus.
    @MainActor
    func testShouldFormatAWordAndClearIt() throws {
      let bar = TextBlockAccessibilityID.Bar.touch
      let (line, bold, clear) = (FolioRow.text(Seeded.block("trip-plan", "day-2")), bar.id("bold"), bar.id("clear-formatting"))
      try Flow(
        id: "folio.editor.format", title: "A word is made bold from the bar above the keyboard, and its formatting is cleared", app: FolioFlows.app, tags: ["editor"],
        launch: FolioFlows.workspace, devices: [.phone, .pad], coverageExemptions: .folio,
        steps: [
          Step("Select a word and make it bold", expected: "Bold is on, and there is something to clear.") { context in
            try context.waitForLaunch()
            try context.openPage(Seeded.page("trip-plan"), titled: "Trip Plan")
            try context.reveal(line).coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 24, dy: 0)).doubleTap()
            try context.waitFor(bold)
            XCTAssertFalse(context.element(bold).isSelected, "the word is plain at first")
            XCTAssertFalse(context.element(clear).isEnabled, "a plain word has nothing to clear")
            try context.tap(bold)
          } assertions: { context in
            try context.waitUntil("Bold to be on") { context.element(bold).isSelected }
            try context.waitUntil("“\(clear)” to be enabled") { context.element(clear).isEnabled }
          },
          Step("Clear its formatting", expected: "Bold is off, nothing is left to clear, and the words are the same.") { context in
            if context.isPhone {
              // A phone's bar runs past the screen's side.
              let start = context.element(bar.id("code")).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
              start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -180, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
            }
            try context.pressEnabled(clear)
          } assertions: { context in
            try context.waitUntil("“\(clear)” to be disabled") { !context.element(clear).isEnabled }
            XCTAssertFalse(context.element(bold).isSelected, "the word is plain again")
            try context.requireValue(line, "Saturday: walk to the old mill", because: "only the look of the words changes")
          },
        ]
      ).run(in: self)
    }
  #endif

  @MainActor
  func testShouldFoldAToggleAndFindAWord() throws {
    let toggle = Seeded.block("every-block", "toggle")
    let inside = FolioRow.text(Seeded.block("every-block", "toggle.inside"))
    try Flow(
      id: "folio.editor.read", title: "Find in Page goes to a word, and a toggle folds", app: FolioFlows.app, tags: ["editor"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Fold and unfold a toggle", expected: "What is inside goes and comes back.") { context in
          try context.waitForLaunch()
          try context.openPage(Seeded.page("every-block"), titled: "Every Block")
          // The lines come into being as they near the screen, so what follows the toggle is brought there first.
          try context.reveal(FolioRow.text(Seeded.block("every-block", "quote")))
          try context.reveal(BlocksAccessibilityID.part(.fold, toggle))
          let wasOpen = context.exists(inside)
          try context.tap(BlocksAccessibilityID.part(.fold, toggle))
          try context.waitUntil("the toggle to turn") { context.exists(inside) != wasOpen }
          try context.tap(BlocksAccessibilityID.part(.fold, toggle))
          try context.waitUntil("the toggle to turn back") { context.exists(inside) == wasOpen }
        },
        Step("Find in Page", expected: "The page scrolls to the match, and says how many there are.") { context in
          try context.choosePageOption(PageAccessibilityID.optionsFind, titled: "Find in Page…")
          try context.type("twice", into: PageAccessibilityID.findField)
        } assertions: { context in
          try context.requirePresent(PageAccessibilityID.findCount, because: "the bar counts the matches")
          try context.requirePresent(FolioRow.text(Seeded.block("every-block", "quote")), because: "the page scrolls to the quote that has the word")
        },
        Step("Close it", expected: "The bar goes.") { context in
          try context.tap(PageAccessibilityID.findClose)
          try context.waitForAbsence(PageAccessibilityID.findField)
        },
      ]
    ).run(in: self)
  }
}
