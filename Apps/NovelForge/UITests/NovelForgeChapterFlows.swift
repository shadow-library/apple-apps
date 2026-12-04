#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeChapterFlows: XCTestCase {
    @MainActor
    func testShouldKeepTypingInTheChapterEditorThroughAnAutosave() throws {
      try Flow(
        id: "novelforge.chapters.editor-typing", title: "The chapter editor keeps focus through typing and autosaves (QA-002)", app: NovelForgeFlows.app,
        tags: ["chapters", "editor"], launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open the drafted chapter", expected: "Chapter 1 shows its imported draft with Edit.") { context in
            try context.openNovel()
            try context.openChapter(1)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
          Step("Edit the title", expected: "Every character lands, the field keeps the keyboard through the autosave, and typing goes on.", audit: .skip) { context in
            try context.tap(ChapterAccessibilityID.readerEdit)
            try context.tap(ChapterAccessibilityID.editorTitle)
            try Self.requireTyping(context, into: ChapterAccessibilityID.editorTitle, "ABCDEFGHIJ", then: "KLMNOPQRST")
          },
          Step("Edit the body", expected: "The body keeps the keyboard the same way.", audit: .skip) { context in
            let body = try context.waitFor(ChapterAccessibilityID.editorBody)
            body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 24)).tap()
            try Self.requireTyping(context, into: ChapterAccessibilityID.editorBody, "abcdefghijklmnopqrst", then: "uvwxyz")
          },
          Step("Finish editing", expected: "Done returns to the chapter, which shows Edit again.") { context in
            try context.tap(ChapterAccessibilityID.editorDone)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldStayInTheNovelWhenGoingBack() throws {
      try Flow(
        id: "novelforge.navigation.compact-back", title: "Back inside a novel stays in the novel (QA-003)", app: NovelForgeFlows.app, tags: ["navigation"],
        launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open chapter 1", expected: "The novel opens on its chat, then the chapter list, then chapter 1.") { context in
            try context.openNovel()
            try context.openChapter(1)
          },
          Step("Go back from the chapter", expected: "Back shows the chapter list and stays there.") { context in
            try context.goBack()
          } assertions: { context in
            try context.requireSettled(on: ChapterAccessibilityID.chapterRow(1), because: "Back from a chapter returns to the chapter list")
          },
          Step("Swipe back from the chapter", expected: "An edge swipe from chapter 1 returns to the chapter list and stays there.") { context in
            try context.tap(ChapterAccessibilityID.chapterRow(1))
            try context.waitForAbsence(ChapterAccessibilityID.chapterRow(1))
            let window = context.app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
              .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)), withVelocity: .default, thenHoldForDuration: 0.1)
          } assertions: { context in
            try context.requireSettled(on: ChapterAccessibilityID.chapterRow(1), because: "the swipe returns to the chapter list")
          },
          Step("Go back from the chapter list", expected: "Back shows the chat, with the novel's bar.") { context in
            try context.goBack()
          } assertions: { context in
            try context.requireSettled(on: ChatAccessibilityID.composerMessage, because: "Back from the chapter list returns to the chat")
            try context.requirePresent(NavigationAccessibilityID.compactChapters, because: "the chat shows the novel's bar")
          },
          Step("Go to Waiting on you and back", expected: "Back from Waiting on you returns to the chat.") { context in
            try context.tap(NavigationAccessibilityID.compactWaiting)
            try context.waitForAbsence(ChatAccessibilityID.composerMessage)
            try context.goBack()
          } assertions: { context in
            try context.requireSettled(on: ChatAccessibilityID.composerMessage, because: "Back from Waiting on you returns to the chat")
          },
          Step("Go to the Story Bible from More and back", expected: "Back from the Story Bible returns to the chat.") { context in
            try context.tap(NavigationAccessibilityID.compactMore)
            try context.tap(NavigationAccessibilityID.compactMoreStoryBible)
            try context.waitForAbsence(ChatAccessibilityID.composerMessage)
            try context.goBack()
          } assertions: { context in
            try context.requireSettled(on: ChatAccessibilityID.composerMessage, because: "Back from the Story Bible returns to the chat")
          },
          Step("Leave the novel and open it again", expected: "Back from the chat shows the library; the novel opens on its chat again.") { context in
            try context.goBack()
            try context.waitForAbsence(ChatAccessibilityID.composerMessage)
            try context.openNovel()
          } assertions: { context in
            try context.requireSettled(on: ChatAccessibilityID.composerMessage, because: "the novel opened again from the library")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldAskForAProviderBeforeRunningAQueuedJobHere() throws {
      try Flow(
        id: "novelforge.chapters.queued-provider", title: "A job queued for the worker asks for a provider before it runs here (QA-009)", app: NovelForgeFlows.app,
        tags: ["chapters", "provider"], launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Generate chapter 2", expected: "On an iPhone the generation is queued for the device that runs jobs, with Run on This Device offered and no provider asked for.") {
            context in
            try context.openNovel()
            try context.openChapter(2)
            try context.tap(ChapterAccessibilityID.generate)
            try context.confirmSheet(ChapterAccessibilityID.generationConfirm)
            try context.waitFor(Self.stripRunHere)
          } assertions: { context in
            try context.requireAbsent(ShellAccessibilityID.providerPicker.id, because: "queuing for another device sends nothing from here")
          },
          Step("Run it on this device", expected: "The provider sheet asks for a provider before anything is sent; Not Now leaves the job queued.") { context in
            try context.tap(Self.stripRunHere)
            try context.waitFor(ShellAccessibilityID.providerPicker.id)
            try context.tap(ShellAccessibilityID.providerNotNow.id)
            try context.waitForAbsence(ShellAccessibilityID.providerPicker.id)
          } assertions: { context in
            try context.requirePresent(Self.stripRunHere, because: "the generation is still queued and can be run here later")
          },
          Step("Run it from Waiting on you", expected: "Waiting on you lists the queued generation; Run on This Device asks for a provider too, and Not Now leaves it waiting.") {
            context in
            try context.goBack()
            try context.goBack()
            try context.tap(NavigationAccessibilityID.compactWaiting)
            try context.tapFirst(withPrefix: Self.waitingRunHere, because: "Waiting on you lists the queued generation")
            try context.waitFor(ShellAccessibilityID.providerPicker.id)
            try context.tap(ShellAccessibilityID.providerNotNow.id)
            try context.waitForAbsence(ShellAccessibilityID.providerPicker.id)
          } assertions: { context in
            _ = try context.requireFirst(withPrefix: Self.waitingRunHere, because: "the generation is still waiting after Not Now")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldAskForAProviderBeforeRunningAReviewFromChecks() throws {
      try Flow(
        id: "novelforge.chapters.checks-provider", title: "A review run here from Checks asks for a provider first (QA-009)", app: NovelForgeFlows.app,
        tags: ["chapters", "provider"], launch: NovelForgeFlows.drafted, devices: [.phone], coverageExemptions: [.label("Sheet Grabber")],
        steps: [
          Step("Open Checks on chapter 1", expected: "Checks is in the chapter's own bar, not an overflow menu, and opens the sheet.") { context in
            try context.openNovel()
            try context.openChapter(1)
            try context.tap(ChapterAccessibilityID.chapterChecks)
            try context.waitFor(ChapterAccessibilityID.checksRun)
          },
          Step("Ask for the AI review", expected: "On an iPhone the review is queued, with Run on This Device offered and no provider asked for.") { context in
            try context.tap(ChapterAccessibilityID.checksRun)
            _ = try context.requireFirst(withPrefix: Self.checksRunHere, because: "the review is queued for the device that runs jobs")
          } assertions: { context in
            try context.requireAbsent(ShellAccessibilityID.providerPicker.id, because: "queuing for another device sends nothing from here")
          },
          Step("Run it on this device", expected: "The provider sheet asks before anything is sent; Not Now leaves the review queued.") { context in
            try context.tapFirst(withPrefix: Self.checksRunHere, because: "the queued review offers it")
            try context.waitFor(ShellAccessibilityID.providerPicker.id)
            try context.tap(ShellAccessibilityID.providerNotNow.id)
            try context.waitForAbsence(ShellAccessibilityID.providerPicker.id)
          } assertions: { context in
            _ = try context.requireFirst(withPrefix: Self.checksRunHere, because: "the review is still queued")
          },
        ]
      ).run(in: self)
    }

    private static let checksRunHere = "novelforge.chapters.checks.\(ChapterAccessibilityID.JobLineAction.runHere.rawValue).row."
    private static let stripRunHere = ChapterAccessibilityID.jobLineAction(.runHere, line: ChapterAccessibilityID.jobLine(kind: "generate", review: nil), on: .strip)
    private static let waitingRunHere = "novelforge.pending.waiting.\(ChapterAccessibilityID.JobLineAction.runHere.rawValue).row.chapter-2-"

    @MainActor
    private static func requireTyping(_ context: FlowContext, into identifier: String, _ first: String, then second: String) throws {
      let field = context.element(identifier)
      try requireFocus(context, on: identifier, "before typing")
      field.typeText(first)
      try requireValue(context, of: identifier, containing: first)
      try requireFocus(context, on: identifier, "after typing \(first)")
      try context.waitUntil("the edit to be saved", timeout: 10) { !context.exists(ChapterAccessibilityID.editorUnsaved) }
      try context.requirePresent(ChapterAccessibilityID.editorSaved, because: "the edit was autosaved")
      try requireFocus(context, on: identifier, "after the autosave")
      field.typeText(second)
      try requireValue(context, of: identifier, containing: first + second)
      try requireFocus(context, on: identifier, "after typing \(second)")
    }

    @MainActor
    private static func requireFocus(_ context: FlowContext, on identifier: String, _ moment: String) throws {
      let focused = context.app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true AND identifier == %@", identifier)).firstMatch
      try context.waitUntil("“\(identifier)” to keep keyboard focus \(moment)", timeout: 2) { focused.exists }
      guard context.app.keyboards.count > 0 else { throw FlowExpectationFailure("The keyboard went away \(moment)") }
    }

    @MainActor
    private static func requireValue(_ context: FlowContext, of identifier: String, containing typed: String) throws {
      let field = context.element(identifier)
      try context.waitUntil("“\(identifier)” to hold \(typed); it holds \(String((field.value as? String ?? "").suffix(80)))", timeout: 2) {
        (field.value as? String ?? "").contains(typed)
      }
    }
  }
#endif
