#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeChatFlows: XCTestCase {
    @MainActor
    func testShouldShowTheChangesSheetOfAFreshChat() throws {
      try NovelForgeFlows.requirePhone()
      try Flow(
        id: "novelforge.chat.changes", title: "Changes opens on a fresh chat with its close and empty state (QA-012)", app: NovelForgeFlows.app, tags: ["chat"],
        launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open Changes", expected: "The Changes sheet shows its Close button and says no change has been applied yet.") { context in
            try context.openNovel()
            try context.tap(ChatAccessibilityID.changesButton)
            try context.waitFor(ChatAccessibilityID.changesClose)
          } assertions: { context in
            try context.requirePresent(ChatAccessibilityID.changesEmpty, because: "a fresh chat has applied no change")
          },
          Step("Close Changes", expected: "Close returns to the chat.") { context in
            try context.tap(ChatAccessibilityID.changesClose)
            try context.waitForAbsence(ChatAccessibilityID.changesClose)
          } assertions: { context in
            try context.requirePresent(ChatAccessibilityID.composerMessage, because: "the chat is back")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldAskForAProviderBeforeSendingInAnOwnerChat() throws {
      try NovelForgeFlows.requirePhone()
      try Flow(
        id: "novelforge.chat.provider", title: "A chat message asks for a provider before anything is sent", app: NovelForgeFlows.app, tags: ["chat", "provider"],
        launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Send a message without a provider", expected: "The provider sheet opens before the message is sent.") { context in
            try context.openNovel()
            try context.send("What should Mara find in the harbour office?")
            try context.waitFor(ShellAccessibilityID.providerPicker.id)
          } assertions: { context in
            try context.requirePresent(ShellAccessibilityID.providerNotNow.id, because: "the sheet can be declined")
          },
          Step("Decline", expected: "Not Now closes the sheet and the composer offers Send, with nothing running.") { context in
            try context.tap(ShellAccessibilityID.providerNotNow.id)
            try context.waitForAbsence(ShellAccessibilityID.providerPicker.id)
          } assertions: { context in
            try context.waitForReplyToSettle("nothing was sent")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldSendAgainAfterLeavingTheDemoChatForTheLibrary() throws {
      try NovelForgeFlows.requirePhone()
      try Flow(
        id: "novelforge.demo.chat-round-trip", title: "The demo chat sends again after a trip to the library (QA-004)", app: NovelForgeFlows.app,
        tags: ["chat", "demo"], launch: NovelForgeFlows.fresh, devices: [.phone],
        steps: [
          Step("Enter the demo and open the sample novel", expected: "The demo banner shows and the sample novel opens on its chat.") { context in
            try context.enterDemo()
            try context.openNovel()
          },
          Step("Send a message", expected: "After the demo's consent the reply finishes and Send returns.") { context in
            try context.send("brainstorm please")
            context.allowConsentIfAsked()
            try context.waitForReplyToSettle("the first reply finished")
          },
          Step("Leave for the library and come back", expected: "The novel opens on its chat again.") { context in
            try context.goBack()
            try context.waitForAbsence(ChatAccessibilityID.composerMessage)
            try context.openNovel()
          },
          Step("Send again", expected: "The second message is in the transcript and Send returns once its reply finishes.") { context in
            try context.send("what should happen next")
            try context.waitForReplyToSettle("the reply after coming back finished")
          } assertions: { context in
            XCTAssertTrue(context.app.staticTexts["what should happen next"].firstMatch.exists, "the message sent after coming back is in the transcript")
          },
          Step("Leave while a reply runs and come back", expected: "The reply left running settles, and the next message sends.") { context in
            try context.send("tell me about Ines")
            try context.goBack()
            try context.waitForAbsence(ChatAccessibilityID.composerMessage)
            try context.openNovel()
            try context.waitForReplyToSettle("the reply left running settled")
            try context.send("who is the culprit")
            try context.waitForReplyToSettle("the composer left Stop after the reply left running")
          } assertions: { context in
            XCTAssertTrue(context.app.staticTexts["who is the culprit"].firstMatch.exists, "the last message is in the transcript")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldWriteAndApproveTheFirstChapterOfTheSampleNovel() throws {
      try NovelForgeFlows.requirePhone()
      try Flow(
        id: "novelforge.demo.first-chapter", title: "The demo writes and approves chapter 1 of the sample novel", app: NovelForgeFlows.app, tags: ["demo", "chapters"],
        launch: NovelForgeFlows.fresh, devices: [.phone],
        steps: [
          Step("Open the sample novel's chapter 1", expected: "Chapter 1 has a plan and waits for its draft.") { context in
            try context.enterDemo()
            try context.openNovel()
            try context.openChapter(1)
            try context.waitFor(ChapterAccessibilityID.readerAwaitingDraft)
          },
          Step("Generate the chapter", expected: "After the generation sheet and the demo's consent the draft arrives with Approve.") { context in
            try context.tap(ChapterAccessibilityID.generate)
            try context.confirmSheet(ChapterAccessibilityID.generationConfirm)
            try context.tap(ShellAccessibilityID.consentAllow.id)
            try context.waitFor(ChapterAccessibilityID.approve, timeout: NovelForgeFlows.generationTimeout)
          } assertions: { context in
            try context.requireAbsent(ChapterAccessibilityID.readerAwaitingDraft, because: "the chapter has its draft")
          },
          Step("Approve it", expected: "The chapter shows as approved.") { context in
            try context.tap(ChapterAccessibilityID.approve)
            try context.waitFor(ChapterAccessibilityID.approved)
          },
        ]
      ).run(in: self)
    }
  }
#endif
