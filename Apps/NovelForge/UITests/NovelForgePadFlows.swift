#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgePadFlows: XCTestCase {
    @MainActor
    func testShouldReachANovelAndItsChatInTheThreeColumnsInPortrait() throws {
      try Self.threeColumns(.portrait).run(in: self)
    }

    @MainActor
    func testShouldReachANovelAndItsChatInTheThreeColumnsInLandscape() throws {
      try Self.threeColumns(.landscape).run(in: self)
    }

    @MainActor
    func testShouldOpenEveryChapterSheet() throws {
      try Flow(
        id: "novelforge.pad.chapter-sheets", title: "Every sheet and page of a drafted chapter opens on iPad (NF-027, NF-028)", app: NovelForgeFlows.app,
        tags: ["pad", "chapters"], launch: NovelForgeFlows.drafted, devices: [.pad], orientation: .landscape, coverageExemptions: Self.systemSidebarToggle,
        steps: [
          Step("Open chapter 1", expected: "The chapter shows its draft and its actions.") { context in
            try Self.openChapterOne(context)
          },
          Step("Read its plan", expected: "The plan opens over the chapter and closes on Done.") { context in
            try Self.open(ChapterAccessibilityID.chapterPlan, thenClose: ChapterAccessibilityID.planDone, in: context)
          },
          Step("Comment on a passage", expected: "The passage sheet opens and Cancel closes it.") { context in
            try Self.open(ChapterAccessibilityID.chapterComment, thenClose: ChatAccessibilityID.passageCommentCancel, in: context)
          },
          Step("Open Checks", expected: "Checks opens and closes on Done.") { context in
            try Self.open(ChapterAccessibilityID.chapterChecks, thenClose: ChapterAccessibilityID.checksDone, in: context)
          },
          Step("Open the summary", expected: "The summary sheet opens and Cancel closes it.") { context in
            try Self.open(ChapterAccessibilityID.chapterSummary, thenClose: ChapterAccessibilityID.summarizeCancel, in: context)
          },
          Step("Open the details", expected: "Costs and the writer's view open and close on Done.") { context in
            try Self.open(ChapterAccessibilityID.chapterDetails, thenClose: ChapterAccessibilityID.costsDone, in: context)
          },
          Step("Ask to generate", expected: "The generation sheet opens and Cancel starts nothing.") { context in
            try Self.open(ChapterAccessibilityID.generate, thenClose: ChapterAccessibilityID.generationCancel, in: context)
          },
          Step("Ask to delete the draft, then keep it", expected: "The question opens and Cancel keeps the draft.") { context in
            try Self.open(ChapterAccessibilityID.chapterDeleteDraft, thenClose: ChapterAccessibilityID.deleteDraftCancel, in: context)
          } assertions: { context in
            try context.requirePresent(ChapterAccessibilityID.readerEdit, because: "the draft is still there")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldRestoreAnEarlierVersion() throws {
      try Flow(
        id: "novelforge.pad.restore-version", title: "Versions opens on iPad and an earlier version is restored after a question", app: NovelForgeFlows.app,
        tags: ["pad", "chapters"], launch: NovelForgeFlows.drafted, devices: [.pad], orientation: .landscape,
        coverageExemptions: Self.systemSidebarToggle + NovelForgeFlows.keyboardTip,
        steps: [
          Step("Change the chapter", expected: "The new title is saved.", audit: .skip) { context in
            try Self.openChapterOne(context)
            try context.tap(ChapterAccessibilityID.readerEdit)
            try context.type("Changed ", into: ChapterAccessibilityID.editorTitle)
            try context.tap(ChapterAccessibilityID.editorDone)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
          Step("Open Versions", expected: "The versions list the earlier text with Restore.") { context in
            try context.tap(ChapterAccessibilityID.chapterVersions)
            _ = try context.requireFirst(withPrefix: ChapterAccessibilityID.versionsRestoreRowPrefix, because: "the text before the change is a version")
          },
          Step("Restore it", expected: "Restore asks first; Restore in the question brings the text back.") { context in
            try context.tapFirst(withPrefix: ChapterAccessibilityID.versionsRestoreRowPrefix, because: "the earlier version can be restored")
            try context.tap(ChapterAccessibilityID.versionsRestoreConfirm)
            try context.waitForAbsence(ChapterAccessibilityID.versionsRestoreConfirm)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldOpenAWaitingItemFromTheChatAndTheNextChapterTile() throws {
      try Flow(
        id: "novelforge.pad.waiting-and-next", title: "A waiting item and the Next chapter tile open their chapter on iPad (NF-040, NF-041)", app: NovelForgeFlows.app,
        tags: ["pad", "chapters", "chat"], launch: NovelForgeFlows.drafted, devices: [.pad], orientation: .landscape, coverageExemptions: Self.systemSidebarToggle,
        steps: [
          Step("Show what is waiting", expected: "The chat's Waiting on you lists chapter 1's review.") { context in
            try context.tapFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel")
            try context.showSection("chat")
            try context.tap(ChatAccessibilityID.trayShow)
            _ = try context.requireFirst(withPrefix: PendingAccessibilityID.openRowBase + ".row.", because: "chapter 1 waits for its review")
          },
          Step("Open it", expected: "Chapter 1 opens in the detail.") { context in
            try context.tapFirst(withPrefix: PendingAccessibilityID.openRowBase + ".row.", because: "the item leads to its chapter")
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
          Step("Tap the Next chapter tile", expected: "The overview's tile opens a chapter's page.") { context in
            try context.showSection("overview")
            try context.scrollDetail(to: LibraryAccessibilityID.overviewTile(.nextChapter))
            try context.tap(LibraryAccessibilityID.overviewTile(.nextChapter))
            try context.waitForAbsence(LibraryAccessibilityID.overviewTile(.nextChapter))
          } assertions: { context in
            try context.waitUntil("the next chapter's page") {
              context.exists(ChapterAccessibilityID.readerAwaitingDraft) || context.exists(ChapterAccessibilityID.readerEdit)
            }
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldLoadASectionChosenFromAnOpenPage() throws {
      try Flow(
        id: "novelforge.pad.switch-section", title: "A section chosen while another section's page is open loads (NF-042)", app: NovelForgeFlows.app,
        tags: ["pad", "navigation"], launch: NovelForgeFlows.drafted, devices: [.pad], orientation: .landscape, coverageExemptions: Self.systemSidebarToggle,
        steps: [
          Step("Open a chapter", expected: "Chapter 1 fills the detail.") { context in
            try Self.openChapterOne(context)
          },
          Step("Choose Chat", expected: "The chat loads with its composer.") { context in
            try context.showSection("chat")
            try context.requireSettled(on: ChatAccessibilityID.composerMessage, because: "the chat loaded instead of staying on its loading state")
          },
          Step("Open the chapter again, then choose the overview", expected: "The overview loads its tiles.") { context in
            try context.showSection("reader")
            if !context.exists(ChapterAccessibilityID.readerEdit) { try context.tap(ChapterAccessibilityID.chapterRow(1)) }
            try context.waitFor(ChapterAccessibilityID.readerEdit)
            try context.showSection("overview")
            try context.requireSettled(on: LibraryAccessibilityID.overviewTile(.drafted), because: "the overview loaded")
          },
          Step("Go back to the chapters", expected: "The chapter list or the open chapter shows, not a loading state.") { context in
            try context.showSection("reader")
            try context.waitUntil("the chapters") {
              context.exists(ChapterAccessibilityID.readerEdit) || context.exists(ChapterAccessibilityID.chapterRow(1))
            }
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldOpenAChapterAfterDeletingANewDraft() throws {
      try Flow(
        id: "novelforge.pad.delete-new-draft", title: "A chapter still opens after the draft of a chapter just started is deleted", app: NovelForgeFlows.app,
        tags: ["pad", "chapters"], launch: NovelForgeFlows.drafted, devices: [.pad], orientation: .landscape,
        coverageExemptions: Self.systemSidebarToggle + NovelForgeFlows.keyboardTip,
        steps: [
          Step("Start the next chapter and write a line", expected: "The new chapter shows its text.", audit: .skip) { context in
            try context.tapFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel")
            try context.showSection("reader")
            try context.tap(ChapterAccessibilityID.readerStartNext)
            try context.type("A first line.", into: ChapterAccessibilityID.editorBody)
            try context.tap(ChapterAccessibilityID.editorDone)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
          Step("Delete its draft", expected: "The chapter list comes back.") { context in
            try context.tap(ChapterAccessibilityID.chapterDeleteDraft)
            try context.tap(ChapterAccessibilityID.deleteDraftConfirm)
            try context.waitFor(ChapterAccessibilityID.chapterRow(1))
          },
          Step("Open chapter 1", expected: "Its page opens.") { context in
            try context.tap(ChapterAccessibilityID.chapterRow(1))
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    private static func openChapterOne(_ context: FlowContext) throws {
      try context.tapFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel")
      try context.showSection("reader")
      try context.tap(ChapterAccessibilityID.chapterRow(1))
      try context.waitFor(ChapterAccessibilityID.readerEdit)
    }

    @MainActor
    private static func open(_ button: String, thenClose close: String, in context: FlowContext) throws {
      try context.tap(button)
      try context.tap(close)
      try context.waitForAbsence(close)
    }

    /// The split view's own toggle carries no identifier.
    private static let systemSidebarToggle: [CoverageExemption] = [.label("Hide Sidebar"), .label("Show Sidebar")]

    @MainActor
    private static func threeColumns(_ orientation: UITestOrientation) -> Flow {
      Flow(
        id: "novelforge.pad.three-columns-\(orientation.rawValue)", title: "The iPad's three columns reach a novel and its chat (\(orientation.rawValue))",
        app: NovelForgeFlows.app, tags: ["pad", "library"], launch: NovelForgeFlows.drafted, devices: [.pad], orientation: orientation,
        coverageExemptions: Self.systemSidebarToggle,
        steps: [
          Step("Launch into the library", expected: "The library column lists the scenario's novel, ready to tap without opening the sidebar first.") { context in
            let row = try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel")
            try context.waitUntil("the novel's row to be hittable") { row.isHittable }
          },
          Step("Open the novel", expected: "Its overview fills the detail and its sections, the chat among them, can be tapped beside it.") { context in
            try context.tapFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel")
            try context.waitFor(LibraryAccessibilityID.overviewTile(.drafted))
          } assertions: { context in
            let chat = try context.waitFor(NavigationAccessibilityID.sectionRow("chat"))
            try context.waitUntil("the chat's section row to be hittable, not covered by the library") { chat.isHittable }
          },
          Step("Open its chat", expected: "The chat's composer shows in the detail.") { context in
            try context.tap(NavigationAccessibilityID.sectionRow("chat"))
            try context.waitFor(ChatAccessibilityID.composerMessage)
          },
        ])
    }
  }
#endif
