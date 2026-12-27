import ShadowUITesting
import XCTest

nonisolated final class FolioPageFlows: XCTestCase {
  @MainActor
  func testShouldAddASubpageAndMoveIt() throws {
    let trip = Seeded.page("trip-plan")
    let projects = Seeded.page("projects")
    try Flow(
      id: "folio.pages.subpage-and-move", title: "A subpage is made inside a page and moved to a folder", app: FolioFlows.app, tags: ["pages"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Make a subpage", expected: "It opens under its title, and names the page it is in.") { context in
          try context.waitForLaunch()
          try context.openPage(trip, titled: "Trip Plan")
          try context.choosePageOption(LibraryAccessibilityID.menuNewInside, titled: "New Subpage")
          try context.waitUntil("an empty page inside Trip Plan") { context.exists(FolioRow.breadcrumb(trip)) }
          try context.type("Train tickets", into: PageAccessibilityID.title)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Train tickets", because: "the title is typed on the page itself")
        },
        Step("Go back to its parent", expected: "The page around it lists it.") { context in
          try context.tap(FolioRow.breadcrumb(trip))
          try context.requireValue(PageAccessibilityID.title, "Trip Plan", because: "the breadcrumb leads to the parent")
        } assertions: { context in
          try context.waitUntil("the subpage on its parent") { context.childRow(naming: "Train tickets").exists }
        },
        // A message goes by itself after a while, so a step takes its Undo before it is captured and audited.
        Step("Move it to Projects and take that back", expected: "The folder is found by its name, the page moves into it, and Undo puts it back.") { context in
          let row = context.childRow(naming: "Train tickets")
          try context.reveal(row.identifier)
          row.tapOrClick()
          try context.requireValue(PageAccessibilityID.title, "Train tickets", because: "the subpage opens")
          try context.choosePageOption(LibraryAccessibilityID.menuMove, titled: "Move to…")
          try context.type("Projects", into: LibraryAccessibilityID.pickerField)
          try context.waitFor(FolioRow.place(projects))
          try context.pressEnabled(LibraryAccessibilityID.moveConfirm)
          try context.waitFor(FolioRow.breadcrumb(projects))
          try context.requireAbsent(FolioRow.breadcrumb(trip), because: "the page left Trip Plan")
          try context.tap(LibraryAccessibilityID.toastUndo)
        } assertions: { context in
          try context.requirePresent(FolioRow.breadcrumb(trip), because: "the page is in Trip Plan again")
          try context.requireAbsent(FolioRow.breadcrumb(projects), because: "it is not in Projects anymore")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldTakeAQuickNote() throws {
    try Flow(
      id: "folio.pages.quick-note", title: "Quick Note opens an empty page without a question", app: FolioFlows.app, tags: ["pages"], launch: FolioFlows.workspace,
      devices: [.phone], coverageExemptions: .folio,
      steps: [
        Step("Choose Quick Note", expected: "An empty page opens.") { context in
          try context.waitForLaunch()
          try context.open(.home)
          try context.openNewMenu()
          try context.chooseItem(LibraryAccessibilityID.newMenuQuickNote, titled: "Quick Note")
          try context.type("Call the plumber", into: PageAccessibilityID.title)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Call the plumber", because: "the title is typed on the page itself")
        },
        Step("Go back", expected: "The note is at the top of the workspace.") { context in
          try context.goBack()
        } assertions: { context in
          // The note is the last page, and a list on iOS has only the rows near the screen.
          try context.reveal(FolioRow.outline(Seeded.page("people")))
          try context.waitUntil("the note among the pages") { context.row(withPrefix: FolioRow.outline, naming: "Call the plumber").exists }
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldFavoriteAndTagAPage() throws {
    let budget = Seeded.page("budget-notes")
    let someday = Seeded.tag("someday")
    try Flow(
      id: "folio.pages.favorite-and-tag", title: "A page becomes a favorite and takes a tag", app: FolioFlows.app, tags: ["pages"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Open a page two pages down", expected: "Its branch opens on the way.") { context in
          try context.waitForLaunch()
          try context.openPage(budget, inside: [Seeded.page("projects"), Seeded.page("garden-redesign")], titled: "Budget Notes")
        } assertions: { context in
          try context.requireAbsent(FolioRow.favorite(budget), because: "it is no favorite yet")
        },
        Step("Put a tag on it", expected: "Typing the start of a tag's name and Return adds it.") { context in
          try context.tap(LibraryAccessibilityID.tagsAdd)
          try context.type("some" + FlowContext.returnKey, into: LibraryAccessibilityID.tagsField)
        } assertions: { context in
          try context.requirePresent(FolioRow.chip(someday), because: "the page has the tag Someday")
        },
        Step("Add another by making it", expected: "A name no tag has makes a new one.") { context in
          try context.type("nursery" + FlowContext.returnKey, into: LibraryAccessibilityID.tagsField)
        } assertions: { context in
          try context.waitUntil("the new tag") { context.row(withPrefix: FolioRow.chips, naming: "nursery").exists }
          try context.requireCount(2, withPrefix: FolioRow.chips, because: "the page has two tags")
        },
        Step("Add it to the favorites", expected: "The star puts it into the list of favorites.") { context in
          try context.tap(PageAccessibilityID.favorite)
          try context.showWorkspace()
          try context.reveal(FolioRow.favorite(budget))
        },
        Step("Open the tag", expected: "The page is among the tag's pages.") { context in
          try context.press(FolioRow.tag(someday))
        } assertions: { context in
          try context.requirePresent(FolioRow.taggedPage(budget), because: "Budget Notes is tagged Someday")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldTrashRestoreAndDeletePages() throws {
    let block = Seeded.page("every-block")
    let ideas = Seeded.page("old-ideas")
    try Flow(
      id: "folio.pages.trash", title: "A page goes to the trash, comes back, and another is deleted for good", app: FolioFlows.app, tags: ["pages"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        // The message with Undo goes by itself after a while, so the step takes it before it is captured and audited.
        Step("Move a page to the trash and take that back", expected: "The page closes, and Undo opens it again.") { context in
          try context.waitForLaunch()
          try context.openPage(block, titled: "Every Block")
          try context.choosePageOption(LibraryAccessibilityID.menuTrash, titled: "Move to Trash")
          try context.waitFor(LibraryAccessibilityID.toastUndo)
          try context.requireAbsent(PageAccessibilityID.title, because: "a page in the trash does not stay on screen")
          try context.tap(LibraryAccessibilityID.toastUndo)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Every Block", because: "undo goes back to where the owner was")
        },
        Step("Trash it again and restore it", expected: "The trash lists it, and Restore puts it back.") { context in
          try context.choosePageOption(LibraryAccessibilityID.menuTrash, titled: "Move to Trash")
          try context.requireAbsent(PageAccessibilityID.title, because: "the page closes")
          try context.open(.trash)
          try context.press(FolioRow.trashRestore(block))
          try context.waitForAbsence(FolioRow.trash(block))
        } assertions: { context in
          try context.requirePresent(FolioRow.trash(ideas), because: "the other page stays in the trash")
        },
        Step("Delete the other one forever", expected: "It asks first, and then the page is gone.") { context in
          try context.press(FolioRow.trashDelete(ideas))
          try context.waitFor(LibraryAccessibilityID.trashDeleteConfirm)
          try context.requirePresent(FolioRow.trash(ideas), because: "nothing is deleted before the answer")
          try context.tap(LibraryAccessibilityID.trashDeleteConfirm)
          try context.waitForAbsence(FolioRow.trash(ideas))
        } assertions: { context in
          try context.waitUntil("the trash to be empty") { !context.element(LibraryAccessibilityID.trashEmpty).isEnabled }
        },
        Step("Open the restored page", expected: "It is in the list with its text.") { context in
          try context.openPage(block, titled: "Every Block")
        } assertions: { context in
          try context.requireValue(FolioRow.text(Seeded.block("every-block", "heading-1")), "Large heading", because: "a restored page keeps its text")
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  /// A page inside the page on screen: a line of its text, or a row below it.
  fileprivate func childRow(naming title: String) -> XCUIElement {
    let line = row(withPrefix: FolioRow.pageLinks, naming: title)
    return line.exists ? line : row(withPrefix: FolioRow.subpages, naming: title)
  }
}
