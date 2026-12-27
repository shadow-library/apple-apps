import ShadowUITesting
import XCTest

nonisolated final class FolioTemplateFlows: XCTestCase {
  @MainActor
  func testShouldAddATemplateFromTheGalleryAndUseIt() throws {
    try Flow(
      id: "folio.templates.gallery", title: "A built-in template becomes the owner's own and makes a page", app: FolioFlows.app, tags: ["templates"], launch: FolioFlows.empty,
      coverageExemptions: .folio,
      steps: [
        // The message with Open goes by itself after a while, so the step takes it before it is captured and audited.
        Step("Add Meeting Notes", expected: "It is added to the owner's templates and opens from the message that says so.") { context in
          try context.waitForLaunch()
          try context.open(.templates)
          try context.press(FolioRow.galleryAdd("meeting_notes"))
          try context.tap(TemplatesAccessibilityID.toastOpen)
          try context.waitFor(TemplatesAccessibilityID.editorUse)
        },
        Step("Use it without an answer", expected: "It says what is missing and makes nothing.") { context in
          try context.tap(TemplatesAccessibilityID.editorUse)
          try context.waitFor(TemplatesAccessibilityID.answer("title"))
          try context.pressEnabled(TemplatesAccessibilityID.pickerCreate)
        } assertions: { context in
          try context.requirePresent(TemplatesAccessibilityID.answerProblem("title"), because: "the meeting needs a name")
        },
        Step("Answer its questions", expected: "The page has the answers where the template asked for them.") { context in
          try context.type("Roof repair", into: TemplatesAccessibilityID.answer("title"))
          try context.reveal(TemplatesAccessibilityID.answer("attendees"))
          try context.type("Clara and Ben", into: TemplatesAccessibilityID.answer("attendees"))
          try context.pressEnabled(TemplatesAccessibilityID.pickerCreate)
          try context.requireValue(PageAccessibilityID.title, "Roof repair", because: "the page opens under the first answer")
        } assertions: { context in
          try context.requireText("Clara and Ben", because: "the page names who is there")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAddThePartsThatFitTheAnswers() throws {
    let template = Seeded.template("visit-notes")
    try Flow(
      id: "folio.templates.conditions", title: "A template of the workspace asks, and its page has only the parts that fit", app: FolioFlows.app, tags: ["templates"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Use Visit Notes from its card", expected: "The sheet opens on its questions.") { context in
          try context.waitForLaunch()
          try context.open(.templates)
          try context.openMenu(of: FolioRow.template(template))
          try context.chooseItem(TemplatesAccessibilityID.cardUse, titled: "Use Template…")
          try context.waitFor(TemplatesAccessibilityID.answer("title"))
        },
        Step("Fill it in", expected: "A part that hangs on an answer comes with it.") { context in
          try context.type("Clara looks at the gate", into: TemplatesAccessibilityID.answer("title"))
          try context.reveal(TemplatesAccessibilityID.answer("topics"))
          try context.type("Hinges and paint", into: TemplatesAccessibilityID.answer("topics"))
          try context.reveal(TemplatesAccessibilityID.answer("follow_up"))
          try context.toggle(TemplatesAccessibilityID.answer("follow_up"))
        },
        Step("Make the page", expected: "It opens with the answers in its text.") { context in
          try context.pressEnabled(TemplatesAccessibilityID.pickerCreate)
          try context.requireValue(PageAccessibilityID.title, "Clara looks at the gate", because: "the first answer is the page's title")
        } assertions: { context in
          try context.requireText("Hinges and paint", because: "the topics are in the text")
          try context.requireText("Set out 2 chairs", because: "the visit is at the house, and two is the usual number of guests")
          try context.requireText("Write a thank-you note", because: "there is something to do afterwards")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLetATemplateMakePagesByItself() throws {
    let template = Seeded.template("weekly-review")
    try Flow(
      id: "folio.templates.repeat", title: "A template that was paused makes pages again, and says on which days", app: FolioFlows.app, tags: ["templates"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Open Weekly Review's setup", expected: "It is paused.") { context in
          try context.waitForLaunch()
          try context.open(.templates)
          try context.press(FolioRow.template(template))
          try context.waitFor(TemplatesAccessibilityID.editorUse)
          // Where there is width the setup is beside the content, with a button that puts it away; elsewhere the flow switches to it.
          if !context.element(TemplatesAccessibilityID.editorPanel).waitForExistence(timeout: 2) { try context.chooseSegment(1, of: TemplatesAccessibilityID.editorMode) }
          try context.reveal(TemplatesAccessibilityID.repeatPaused)
        },
        Step("Let it go on", expected: "The next Mondays are listed, the first a week from today.") { context in
          try context.toggle(TemplatesAccessibilityID.repeatPaused)
          try context.reveal(TemplatesAccessibilityID.repeatNext)
        } assertions: { context in
          try context.requireValue(TemplatesAccessibilityID.repeatNext, containing: "June 22", because: "today is Monday, June 15")
        },
      ]
    ).run(in: self)
  }
}
