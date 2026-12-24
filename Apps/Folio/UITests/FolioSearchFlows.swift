import ShadowUITesting
import XCTest

nonisolated final class FolioSearchFlows: XCTestCase {
  @MainActor
  func testShouldFindWordsInAPageAndOpenIt() throws {
    let garden = Seeded.page("garden-redesign")
    let sunny = Seeded.block("garden-redesign", "sunny")
    try Flow(
      id: "folio.search.find", title: "Words from the middle of a page are found, and the page opens where they are", app: FolioFlows.app, tags: ["search"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Look for a word", expected: "Every page with the word is listed, with the line it is in.") { context in
          try context.waitForLaunch()
          try context.open(.search)
          try context.type("lavender", into: SearchAccessibilityID.field)
          try context.waitFor(FolioRow.match(garden, sunny))
        } assertions: { context in
          try context.requirePresent(FolioRow.hit(garden), because: "Garden Redesign speaks of lavender")
          try context.requirePresent(FolioRow.hit(Seeded.page("plant-list")), because: "Plant List lists it")
          try context.requireAbsent(FolioRow.hit(Seeded.page("trip-plan")), because: "the trip has nothing to do with it")
        },
        Step("Open the line", expected: "The page opens with that line in sight.") { context in
          try context.press(FolioRow.match(garden, sunny))
          try context.requireValue(PageAccessibilityID.title, "Garden Redesign", because: "the line is on this page")
        } assertions: { context in
          try context.waitUntil("the line that was found to be in sight") { context.element(FolioRow.text(sunny)).isHittable }
        },
        Step("Look for what is not there", expected: "Search says that it found nothing.") { context in
          try context.goBack()
          try context.tap(SearchAccessibilityID.clearText)
          try context.type("zeppelin", into: SearchAccessibilityID.field)
        } assertions: { context in
          try context.requirePresent(SearchAccessibilityID.empty, because: "no page has the word")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldOpenAPageByKeyboard() throws {
    try Flow(
      id: "folio.search.open-quickly", title: "On the Mac a page opens by keyboard alone", app: FolioFlows.app, tags: ["search", "menus"], launch: FolioFlows.workspace,
      devices: [.mac], coverageExemptions: .folio,
      steps: [
        Step("Press Command-O", expected: "The panel opens with the caret in its field.") { context in
          try context.waitForLaunch()
          context.app.activate()
          context.pressKey("o")
          try context.waitFor(SearchAccessibilityID.paletteField)
        },
        Step("Type a part of a name", expected: "The page is the first of the list.") { context in
          context.write("old fe")
        } assertions: { context in
          try context.requirePresent(FolioRow.quickPage(Seeded.page("old-fence")), because: "Old Fence starts with the words")
        },
        Step("Press Return", expected: "The page opens and the panel closes.") { context in
          context.pressKey(FlowContext.returnKey, [])
          try context.waitForAbsence(SearchAccessibilityID.paletteField)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Old Fence", because: "Return opens the page that is chosen")
        },
        Step("Open it again and press Escape", expected: "The panel closes and the page stays.") { context in
          context.pressKey("o")
          try context.waitFor(SearchAccessibilityID.paletteField)
          context.pressKey(XCUIKeyboardKey.escape.rawValue, [])
          try context.waitForAbsence(SearchAccessibilityID.paletteField)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Old Fence", because: "Escape changes nothing")
        },
      ]
    ).run(in: self)
  }
}
