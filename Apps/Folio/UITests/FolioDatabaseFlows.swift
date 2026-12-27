import ShadowUITesting
import XCTest

nonisolated final class FolioDatabaseFlows: XCTestCase {
  @MainActor
  func testShouldAddARowAndEditItsValues() throws {
    let row = Captured()
    try Flow(
      id: "folio.database.rows", title: "A row is added and its values are edited, each in the way of its type", app: FolioFlows.app, tags: ["database"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Add a row", expected: "Its title is typed right in the table.") { context in
          try context.waitForLaunch()
          try context.openTasks()
          try context.tap(DatabaseAccessibilityID.newRow)
          try context.type("Water the lawn" + FlowContext.returnKey, into: DatabaseAccessibilityID.cellText)
          let title = context.row(withPrefix: FolioRow.cells, naming: "Water the lawn")
          try context.waitUntil("the new row in the table") { title.exists }
          row.text = title.identifier
        },
        Step("Open it", expected: "Its page has the title and a line for every property.") { context in
          try context.openRow(row.text)
          try context.requireValue(PageAccessibilityID.title, "Water the lawn", because: "the row opens as a page")
        } assertions: { context in
          try context.requirePresent(DatabaseAccessibilityID.rowPanel, because: "a row's page starts with its properties")
          try context.requirePresent(FolioRow.value("tasks", "status"), because: "each property has a line")
        },
        Step("Choose a status and two labels", expected: "One choice closes the list, several leave it open.") { context in
          try context.press(FolioRow.value("tasks", "status"))
          try context.tap(FolioRow.choice("tasks", "status", "in-progress"))
          try context.requireValue(FolioRow.value("tasks", "status"), "In progress", because: "the choice closes the list")
          try context.press(FolioRow.value("tasks", "labels"))
          try context.tap(FolioRow.choice("tasks", "labels", "urgent"))
          try context.tap(FolioRow.choice("tasks", "labels", "outside"))
          try context.closePanel(DatabaseAccessibilityID.cellOptionsDone, holding: FolioRow.choice("tasks", "labels", "urgent"))
        } assertions: { context in
          try context.requireValue(FolioRow.value("tasks", "labels"), "Urgent, Outside", because: "both labels are kept")
        },
        Step("Type a cost", expected: "It reads as money, and the total follows.") { context in
          try context.press(FolioRow.value("tasks", "cost"))
          try context.type("42.5" + FlowContext.returnKey, into: DatabaseAccessibilityID.cellText)
        } assertions: { context in
          try context.requireValue(FolioRow.value("tasks", "cost"), "$42.50", because: "the property is in dollars with two digits")
        },
        Step("Set the date to today", expected: "The day is written when the panel closes.") { context in
          try context.press(FolioRow.value("tasks", "due"))
          try context.tap(SharedAccessibilityID.dateToday)
          try context.closePanel(DatabaseAccessibilityID.cellDateDone, holding: SharedAccessibilityID.dateToday)
        } assertions: { context in
          try context.requireValue(FolioRow.value("tasks", "due"), "Jun 15, 2026", because: "it is June 15 in this workspace")
        },
        Step("Check the box", expected: "One tap checks it.") { context in
          let approved = FolioRow.value("tasks", "approved")
          try context.reveal(approved)
          let before = context.words(of: context.element(approved))
          try context.press(approved)
          try context.waitUntil("the box to change") { context.words(of: context.element(approved)) != before }
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldFilterSortAndGroupRows() throws {
    let (dig, train, plants) = (FolioRow.cell("dig-beds"), FolioRow.cell("book-train"), FolioRow.cell("order-plants"))
    let status = FolioRow.column("tasks", "status")
    try Flow(
      id: "folio.database.view", title: "Rows are filtered for a while, sorted and grouped", app: FolioFlows.app, tags: ["database"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Filter by an area", expected: "Only the garden's rows stay, and a chip says why.") { context in
          try context.waitForLaunch()
          try context.openTasks()
          try context.waitFor(train)
          try context.tap(DatabaseAccessibilityID.barFilter)
          try context.tap(DatabaseAccessibilityID.filterAdd("trial"))
          try context.chooseItem(DatabaseAccessibilityID.filterField(Seeded.property("tasks", "area")), titled: "Area")
          let operand = context.first(withPrefix: DatabaseAccessibilityID.filterChoose(""))
          try context.waitUntil("the new condition") { operand.exists }
          operand.tapOrClick()
          try context.tap(FolioRow.choice("tasks", "area", "garden"))
          try context.closePanel(DatabaseAccessibilityID.panelDone, holding: FolioRow.choice("tasks", "area", "garden"))
        } assertions: { context in
          try context.requireAbsent(train, because: "the train is a matter of travel")
          try context.requirePresent(dig, because: "the beds are in the garden")
          try context.requirePresent(DatabaseAccessibilityID.chipTrial("0"), because: "a chip names the condition")
        },
        Step("Take the filter away", expected: "Every row is back.") { context in
          try context.tap(DatabaseAccessibilityID.chipRemoveTrial("0"))
        } assertions: { context in
          try context.requirePresent(train, because: "nothing hides it anymore")
          try context.requireAbsent(DatabaseAccessibilityID.chipTrial("0"), because: "its chip went with it")
        },
        Step("Sort by title", expected: "The heading of a column sorts by it.") { context in
          try context.waitUntil("the rows in the owner's own order") { context.stands(plants, above: train) }
          try context.openHeading(FolioRow.titleColumn)
          try context.chooseItem(DatabaseLayoutsAccessibilityID.tableColumnSortUp, titled: "Sort Ascending")
        } assertions: { context in
          try context.requirePresent(DatabaseAccessibilityID.chipSort, because: "a chip names the order")
          try context.waitUntil("“Book the Train” above “Order the Plants”") { context.stands(train, above: plants) }
        },
        Step("Take the order away", expected: "The rows go back to the owner's own order.") { context in
          try context.openHeading(FolioRow.titleColumn)
          try context.chooseItem(DatabaseLayoutsAccessibilityID.tableColumnSortRemove, titled: "Remove Sort")
        } assertions: { context in
          try context.waitUntil("“Order the Plants” above “Book the Train”") { context.stands(plants, above: train) }
        },
        Step("Group by status", expected: "Every status has a heading, with its rows below it.") { context in
          try context.openHeading(status)
          try context.chooseItem(DatabaseLayoutsAccessibilityID.tableColumnGroup, titled: "Group by This Property")
        } assertions: { context in
          let toDo = DatabaseLayoutsAccessibilityID.tableGroup(Seeded.option("tasks", "status", "to-do"))
          try context.requirePresent(toDo, because: "rows to do have a heading")
          try context.waitUntil("“Dig the New Beds” under its heading") { context.stands(toDo, above: dig) }
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldShowEveryLayout() throws {
    try Flow(
      id: "folio.database.layouts", title: "The same rows show as a table, a board, a list, a gallery, a calendar and a timeline", app: FolioFlows.app, tags: ["database"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Table", expected: "A row to each line.") { context in
          try context.waitForLaunch()
          try context.openTasks()
        } assertions: { context in
          try context.requirePresent(FolioRow.cell("order-plants"), because: "the table starts with it")
        },
        Step("Board", expected: "A column for each status.") { context in
          try context.showView("tasks", "board")
        } assertions: { context in
          try context.requirePresent(FolioRow.card("dig-beds"), because: "it is still to do")
        },
        Step("List", expected: "Only what is still open.") { context in
          try context.showView("tasks", "list")
        } assertions: { context in
          try context.requirePresent(FolioRow.listRow("fix-gate"), because: "the gate is still broken")
          try context.requireAbsent(FolioRow.listRow("book-train"), because: "the view leaves out what is done")
        },
        Step("Gallery", expected: "A card for each row.") { context in
          try context.showView("tasks", "gallery")
        } assertions: { context in
          try context.requirePresent(FolioRow.card("order-plants"), because: "the gallery starts with it")
        },
        Step("Calendar", expected: "The month of today, with the day marked.") { context in
          try context.showView("tasks", "calendar")
        } assertions: { context in
          try context.requirePresent(DatabaseLayoutsAccessibilityID.calendarDay("2026-06-15"), because: "the month opens on today")
        },
        Step("Timeline", expected: "A bar for each row with a date.") { context in
          try context.showView("tasks", "timeline")
        } assertions: { context in
          #if os(macOS)
            // Beside its title a bar is silent, and the title says its days.
            let row = context.row(withPrefix: DatabaseLayoutsAccessibilityID.timelineRow(""), naming: "Jun 17, 2026")
            try context.waitUntil("a row of the timeline that says its days") { row.exists }
          #else
            try context.waitUntil("a bar of the timeline") { context.first(withPrefix: DatabaseLayoutsAccessibilityID.timelineBar("")).exists }
          #endif
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldBringBackWhatWasDeleted() throws {
    let status = Seeded.property("tasks", "status")
    let card = FolioRow.card("order-plants")
    try Flow(
      id: "folio.database.deleted", title: "A deleted property and a deleted view come back from the settings of the database", app: FolioFlows.app, tags: ["database"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        // The message with Undo goes by itself after a while, so a step waits for that before it is captured and audited.
        Step("Delete a property", expected: "It leaves the list of properties, and Recently Deleted has it.") { context in
          try context.waitForLaunch()
          try context.openTasks()
          try context.tap(DatabaseAccessibilityID.barOptions)
          try context.press(DatabaseAccessibilityID.optionsDeleted)
          try context.waitFor(DatabaseAccessibilityID.deletedEmpty)
          try context.tap(DatabaseAccessibilityID.panelBack)
          try context.press(DatabaseAccessibilityID.optionsProperties)
          try context.press(DatabaseAccessibilityID.property(status))
          try context.press(DatabaseAccessibilityID.propertyDelete)
          try context.waitFor(DatabaseAccessibilityID.property(Seeded.property("tasks", "due")))
          try context.waitForAbsence(DatabaseAccessibilityID.property(status))
          try context.tap(DatabaseAccessibilityID.panelBack)
          try context.press(DatabaseAccessibilityID.optionsDeleted)
          try context.waitForAbsence(DatabaseAccessibilityID.undo)
        } assertions: { context in
          try context.requirePresent(DatabaseAccessibilityID.deletedRestore(status), because: "a deleted property can be brought back")
        },
        Step("Restore it", expected: "Its values are in the table again.") { context in
          try context.press(DatabaseAccessibilityID.deletedRestore(status))
          try context.waitFor(DatabaseAccessibilityID.deletedEmpty)
          try context.closePanel(DatabaseAccessibilityID.panelDone, holding: DatabaseAccessibilityID.deletedEmpty)
          try context.waitForAbsence(DatabaseAccessibilityID.undo)
        } assertions: { context in
          try context.requireValue(FolioRow.cell("dig-beds", "status"), "To do", because: "a deleted property keeps its options and values")
        },
        Step("Delete the gallery and restore it", expected: "The view that comes back is shown.") { context in
          try context.showView("tasks", "gallery")
          try context.waitFor(card)
          try context.tap(DatabaseAccessibilityID.barOptions)
          try context.press(DatabaseAccessibilityID.optionsDeleteView)
          try context.waitForAbsence(card)
          try context.press(DatabaseAccessibilityID.optionsDeleted)
          try context.press(DatabaseAccessibilityID.deletedRestore(Seeded.view("tasks", "gallery")))
          try context.waitFor(DatabaseAccessibilityID.deletedEmpty)
          try context.closePanel(DatabaseAccessibilityID.panelDone, holding: DatabaseAccessibilityID.deletedEmpty)
          try context.waitForAbsence(DatabaseAccessibilityID.undo)
        } assertions: { context in
          try context.requirePresent(card, because: "the gallery is on screen again")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldShowWhereADatabaseIsLinkedFrom() throws {
    let home = FolioRow.linkingPage(Seeded.page("home"))
    try Flow(
      id: "folio.database.backlinks", title: "A database says which pages link to it, and leads to them", app: FolioFlows.app, tags: ["database", "pages"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Open a database that a page mentions", expected: "A closed heading says so, and leaves the room to the rows.") { context in
          try context.waitForLaunch()
          try context.openTasks()
        } assertions: { context in
          try context.requirePresent(PageAccessibilityID.backlinks, because: "Home mentions Tasks")
          try context.requireAbsent(home, because: "the links show once they are asked for")
          try context.requirePresent(FolioRow.cell("order-plants"), because: "the rows are on screen below")
        },
        Step("Open the heading", expected: "Home stands there with the words around its link.") { context in
          try context.press(PageAccessibilityID.backlinks)
        } assertions: { context in
          try context.requirePresent(home, because: "the page that links here is listed")
        },
        Step("Go to the page", expected: "Home opens.") { context in
          try context.press(home)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Home", because: "a page in the list leads to it")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldMoveACardOnTheBoard() throws {
    try Flow(
      id: "folio.database.board", title: "A card moved to another column changes its status", app: FolioFlows.app, tags: ["database"], launch: FolioFlows.workspace,
      devices: [.phone, .pad], coverageExemptions: .folio, steps: Self.moveToDone
    ).run(in: self)
  }

  /// A database has no Undo of its own on iOS, where the system's gestures reach it and no test can make them.
  @MainActor
  func testShouldMoveACardOnTheBoardAndUndoIt() throws {
    try Flow(
      id: "folio.database.board-undo", title: "A card moved to another column changes its status, and Undo moves it back", app: FolioFlows.app, tags: ["database"],
      launch: FolioFlows.workspace, devices: [.mac], coverageExemptions: .folio,
      steps: Self.moveToDone + [
        Step("Take it back", expected: "Undo moves it to where it was.") { context in
          try context.undo()
        } assertions: { context in
          try context.requireValue(FolioRow.cell("dig-beds", "status"), "To do", because: "the move is one step to undo")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  private static var moveToDone: [Step] {
    let dig = FolioRow.card("dig-beds")
    let done = DatabaseLayoutsAccessibilityID.menuGroup(Seeded.option("tasks", "status", "done"))
    return [
      Step("Open the board", expected: "The card stands in the column of what is to do.") { context in
        try context.waitForLaunch()
        try context.openTasks()
        try context.showView("tasks", "board")
        try context.waitFor(dig)
      },
      Step("Move it to Done", expected: "The card's menu moves it, as a drag does.") { context in
        try context.openMenu(of: dig)
        try context.chooseItem(DatabaseLayoutsAccessibilityID.menuMoveTo, titled: "Move to Group")
        try context.chooseItem(done, titled: "Done")
      },
      Step("Look at it in the table", expected: "The row's status is the column's.") { context in
        try context.showView("tasks", "table")
      } assertions: { context in
        try context.requireValue(FolioRow.cell("dig-beds", "status"), "Done", because: "the column wrote its status into the row")
      },
    ]
  }
}

extension FlowContext {
  /// A tap on a title opens its page. On the Mac a click selects the cell, and the row's menu opens it.
  fileprivate func openRow(_ cell: String, file: StaticString = #filePath, line: UInt = #line) throws {
    #if os(macOS)
      try openMenu(of: cell, file: file, line: line)
      try chooseItem(DatabaseAccessibilityID.rowOpen, titled: "Open", file: file, line: line)
    #else
      try press(cell, file: file, line: line)
    #endif
  }

  /// A heading is a menu on iOS. On the Mac its button shows only under the pointer, and a right click opens the same menu.
  fileprivate func openHeading(_ column: String, file: StaticString = #filePath, line: UInt = #line) throws {
    #if os(macOS)
      try openMenu(of: column, file: file, line: line)
    #else
      try press(column, file: file, line: line)
    #endif
  }

  /// Settings are a sheet with a button to close it where there is little width, and else a popover, which leaves with Escape or a tap beside it.
  fileprivate func closePanel(_ done: String, holding content: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let button = element(done)
    if button.waitForExistence(timeout: 2) {
      button.tapOrClick()
    } else {
      #if os(macOS)
        app.typeKey(.escape, modifierFlags: [])
      #else
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()
      #endif
    }
    try waitForAbsence(content, file: file, line: line)
  }

  /// Views are tabs where there is width, and else behind the button with the name of the one on screen.
  fileprivate func showView(_ database: String, _ view: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let tab = DatabaseAccessibilityID.view(Seeded.view(database, view))
    let list = element(DatabaseAccessibilityID.barViews)
    guard list.exists else { return try tap(tab, file: file, line: line) }
    list.tapOrClick()
    try tap(tab, file: file, line: line)
    try closePanel(DatabaseAccessibilityID.panelDone, holding: tab, file: file, line: line)
  }

  fileprivate func stands(_ first: String, above second: String) -> Bool {
    let (first, second) = (element(first), element(second))
    return first.exists && second.exists && first.frame.minY < second.frame.minY
  }
}
