import ShadowUITesting
import XCTest

nonisolated final class FolioTrashFlows: XCTestCase {
  @MainActor
  func testShouldEmptyTheTrash() throws {
    try Flow(
      id: "folio.trash.empty", title: "The trash is emptied, and what was in it is found nowhere anymore", app: FolioFlows.app, tags: ["pages"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: FolioTrash.emptying + [
        Step("Look for a word of the deleted pages", expected: "Search finds nothing.") { context in
          try context.open(.search)
          try context.type("lavender", into: SearchAccessibilityID.field)
        } assertions: { context in
          try context.requirePresent(SearchAccessibilityID.empty, because: "every page that spoke of lavender is gone")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldDeleteAPageFromThePageItself() throws {
    let list = Seeded.page("shopping-list")
    try Flow(
      id: "folio.trash.delete-page", title: "A page in the trash can be read, and deleted for good from there", app: FolioFlows.app, tags: ["pages"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Move a page to the trash and open it there", expected: "It says that it is in the trash, and can still be read.") { context in
          try context.waitForLaunch()
          try context.openPage(list, titled: "Shopping List")
          try context.choosePageOption(LibraryAccessibilityID.menuTrash, titled: "Move to Trash")
          try context.requireAbsent(PageAccessibilityID.title, because: "the page closes")
          try context.open(.trash)
          try context.press(FolioRow.trash(list))
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Shopping List", because: "a page in the trash opens")
          try context.requirePresent(PageAccessibilityID.trashBanner, because: "it says where it is")
          try context.requireText("Oat milk, two cartons", because: "its text is still there")
        },
        Step("Ask to delete it, and keep it", expected: "The question says what happens, and a no changes nothing.") { context in
          try context.press(PageAccessibilityID.trashDelete)
          try context.decline(PageAccessibilityID.trashDeleteCancel, insteadOf: PageAccessibilityID.trashDeleteConfirm)
        } assertions: { context in
          try context.requirePresent(PageAccessibilityID.trashBanner, because: "the page is where it was")
        },
        Step("Delete it forever", expected: "The page closes, and the trash lists it no more.") { context in
          try context.press(PageAccessibilityID.trashDelete)
          try context.tap(PageAccessibilityID.trashDeleteConfirm)
          try context.requireAbsent(PageAccessibilityID.title, because: "a page that is gone cannot stay on screen")
        } assertions: { context in
          try context.requirePresent(FolioRow.trash(Seeded.page("old-ideas")), because: "the trash is on screen again, with the other page")
          try context.requireAbsent(FolioRow.trash(list), because: "the page was deleted for good")
        },
        Step("Go home", expected: "Neither the page nor its conflict is left.") { context in
          try context.open(.home)
          try context.reveal(FolioRow.outline(Seeded.page("house-rules")))
        } assertions: { context in
          try context.requireAbsent(FolioRow.outline(list), because: "the page was deleted")
          // The conflicts stand beside this row, and a list has only the rows near the screen.
          try context.reveal(LibraryAccessibilityID.sidebarPlace(context.isPhone ? "trash" : "templates"))
          try context.requireAbsent(LibraryAccessibilityID.sidebarPlace("conflicts"), because: "the only conflict was on that page")
        },
      ]
    ).run(in: self)
  }
}

/// The steps the iPad takes too, beside its sidebar.
enum FolioTrash {
  @MainActor
  static var emptying: [Step] {
    let (garden, ideas, projects) = (Seeded.page("garden-redesign"), Seeded.page("old-ideas"), Seeded.page("projects"))
    return [
      Step("Move a page with others inside it to the trash", expected: "The trash lists the page, and what is inside goes with it.") { context in
        try context.waitForLaunch()
        try context.openPage(garden, inside: [projects], titled: "Garden Redesign")
        try context.choosePageOption(LibraryAccessibilityID.menuTrash, titled: "Move to Trash")
        try context.requireAbsent(PageAccessibilityID.title, because: "the page closes")
        try context.open(.trash)
      } assertions: { context in
        for page in [garden, ideas] { try context.requirePresent(FolioRow.trash(page), because: "it is in the trash") }
        try context.requireAbsent(FolioRow.trash(Seeded.page("plant-list")), because: "a page inside another one is not listed by itself")
      },
      Step("Ask to empty the trash, and keep it", expected: "It asks first, and a no deletes nothing.") { context in
        try context.pressEnabled(LibraryAccessibilityID.trashEmpty)
        try context.decline(LibraryAccessibilityID.trashEmptyCancel, insteadOf: LibraryAccessibilityID.trashEmptyConfirm)
      } assertions: { context in
        for page in [garden, ideas] { try context.requirePresent(FolioRow.trash(page), because: "nothing was deleted") }
      },
      Step("Empty it", expected: "The trash is empty and says so.") { context in
        try context.pressEnabled(LibraryAccessibilityID.trashEmpty)
        try context.tap(LibraryAccessibilityID.trashEmptyConfirm)
        try context.waitFor(LibraryAccessibilityID.trashNothing)
      } assertions: { context in
        for page in [garden, ideas] { try context.requireAbsent(FolioRow.trash(page), because: "it was deleted for good") }
        try context.waitUntil("nothing to be left to empty") { !context.element(LibraryAccessibilityID.trashEmpty).isEnabled }
      },
      Step("Look into the folder it was in", expected: "The page is gone from there and from the favorites.") { context in
        try context.openPage(projects, titled: "Projects")
      } assertions: { context in
        try context.requirePresent(FolioRow.folderPage(Seeded.page("archive")), because: "what was not in the trash stays")
        try context.requireAbsent(FolioRow.folderPage(garden), because: "the page was deleted with everything inside it")
        try context.showWorkspace()
        try context.requireAbsent(FolioRow.favorite(garden), because: "a page that is gone is no favorite")
      },
    ]
  }
}
