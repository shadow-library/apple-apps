import ShadowUITesting
import XCTest

nonisolated final class FolioSmokeFlows: XCTestCase {
  @MainActor
  func testShouldLaunchIntoAnEmptyWorkspace() throws {
    try Flow(
      id: "folio.smoke.launch", title: "Shadow Folio launches into an empty workspace", app: FolioFlows.app, tags: ["smoke"], launch: FolioFlows.empty, audit: .report,
      coverageExemptions: .folio,
      steps: [
        Step("Launch", expected: "The workspace opens and offers to make the first page.") { context in
          try context.waitForLaunch()
        } assertions: { context in
          try context.requirePresent(LibraryAccessibilityID.sidebarFirstPage, because: "an empty workspace offers its first page")
          try context.requirePresent(LibraryAccessibilityID.sidebarNew, because: "something new can be added from the start")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldReachEveryPlace() throws {
    try Flow(
      id: "folio.smoke.places", title: "Every place of the workspace opens on its own data", app: FolioFlows.app, tags: ["smoke"], launch: FolioFlows.workspace,
      coverageExemptions: .folio, steps: FolioTour.places
    ).run(in: self)
  }

  @MainActor
  func testShouldOpenEveryKindOfPage() throws {
    let block = { (key: String) in Seeded.block("every-block", key) }
    try Flow(
      id: "folio.smoke.pages", title: "A page, a folder, a database and a locked page open", app: FolioFlows.app, tags: ["smoke"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Open a page with every kind of block", expected: "Its first blocks show under its title.") { context in
          try context.waitForLaunch()
          try context.openPage(Seeded.page("every-block"), titled: "Every Block")
        } assertions: { context in
          try context.requireValue(FolioRow.text(block("heading-1")), "Large heading", because: "a heading holds its text")
          try context.requirePresent(BlocksAccessibilityID.heading(block("contents"), block("heading-1")), because: "the contents list the page's headings")
        },
        Step("Scroll to its end", expected: "A picture, a file, a table, columns and a view of a database are drawn on the way.") { context in
          for key in ["todo.done", "toggle"] { try context.reveal(BlocksAccessibilityID.part(key == "toggle" ? .fold : .check, block(key))) }
          for (key, part) in [("image", BlocksAccessibilityID.Part.open), ("file", .open), ("bookmark", .open)] {
            try context.reveal(BlocksAccessibilityID.part(part, block(key)))
          }
          try context.reveal(BlocksAccessibilityID.part(.table, block("table")))
          try context.reveal(FolioRow.text(block("columns.left.text")))
          try context.reveal(BlocksAccessibilityID.part(.open, block("page-link")))
          try context.reveal(BlocksAccessibilityID.part(.open, block("database-view")))
        },
        Step("Open a folder", expected: "It lists the pages in it.") { context in
          try context.openPage(Seeded.page("projects"), titled: "Projects")
        } assertions: { context in
          try context.requirePresent(FolioRow.folderPage(Seeded.page("garden-redesign")), because: "Garden Redesign is in Projects")
          try context.requirePresent(FolioRow.folderPage(Seeded.page("archive")), because: "Archive is in Projects")
        },
        Step("Open a locked page", expected: "It says that it is locked and offers to unlock it.") { context in
          try context.openPage(Seeded.page("house-rules"), titled: "House Rules")
        } assertions: { context in
          try context.requirePresent(PageAccessibilityID.lockUnlock, because: "a locked page can be unlocked")
          try context.requireAbsent(PageAccessibilityID.writeOn, because: "a locked page cannot be written on")
        },
        Step("Unlock it", expected: "It can be written on.") { context in
          try context.tap(PageAccessibilityID.lockUnlock)
          try context.waitForAbsence(PageAccessibilityID.lockUnlock)
        } assertions: { context in
          try context.requirePresent(PageAccessibilityID.writeOn, because: "an unlocked page can be written on")
        },
        Step("Open a database", expected: "It shows its rows.") { context in
          try context.openTasks()
        } assertions: { context in
          try context.requirePresent(DatabaseLayoutsAccessibilityID.tableCell(Seeded.page("order-plants"), "title"), because: "the table shows the first row")
        },
      ]
    ).run(in: self)
  }
}

/// The way through every place, which the iPad walks in both orientations.
enum FolioTour {
  @MainActor
  static var places: [Step] {
    [
      Step("Open Home", expected: "The workspace shows its favorites and its pages.") { context in
        try context.waitForLaunch()
        try context.open(.home)
      } assertions: { context in
        try context.requirePresent(FolioRow.favorite(Seeded.page("garden-redesign")), because: "Garden Redesign is a favorite")
        try context.reveal(FolioRow.outline(Seeded.page("tasks")))
      },
      Step("Open Search", expected: "The field waits for words.") { context in
        try context.open(.search)
      } assertions: { context in
        try context.requireAbsent(SearchAccessibilityID.empty, because: "nothing was looked for yet")
      },
      Step("Open Templates", expected: "The workspace's own templates and the built-in ones are listed.") { context in
        try context.open(.templates)
      } assertions: { context in
        try context.requirePresent(FolioRow.template(Seeded.template("visit-notes")), because: "Visit Notes is a template of the workspace")
        try context.reveal(FolioRow.galleryAdd("recipe"))
      },
      Step("Open Conflicts", expected: "The text another device replaced is listed.") { context in
        try context.open(.conflicts)
      } assertions: { context in
        try context.requirePresent(FolioRow.conflict(Seeded.conflict("shopping-list.milk")), because: "Shopping List has one conflict")
      },
      Step("Open the trash", expected: "The page that was thrown away is listed with a way back.") { context in
        try context.open(.trash)
      } assertions: { context in
        try context.requirePresent(FolioRow.trash(Seeded.page("old-ideas")), because: "Old Ideas is in the trash")
        try context.requirePresent(FolioRow.trashRestore(Seeded.page("old-ideas")), because: "a page in the trash can be restored")
      },
      Step("Open a tag", expected: "The pages with the tag are listed.") { context in
        if context.isPhone { try context.open(.home) }
        try context.press(FolioRow.tag(Seeded.tag("outdoors")))
      } assertions: { context in
        try context.requirePresent(FolioRow.taggedPage(Seeded.page("plant-list")), because: "Plant List is tagged Outdoors")
      },
    ]
  }
}
