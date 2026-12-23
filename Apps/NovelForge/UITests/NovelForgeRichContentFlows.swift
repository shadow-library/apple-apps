#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeRichContentFlows: XCTestCase {
    @MainActor
    func testShouldShowEveryKindOfChapterContent() throws {
      try Flow(
        id: "novelforge.rich.chapter", title: "A chapter's tables, panels, letters, chats and placed scene render", app: NovelForgeFlows.app, tags: ["chapters", "rich"],
        launch: NovelForgeFlows.rich, devices: [.phone],
        steps: [
          Step("Open the chapter", expected: "Styled text and the status window with its table; the placed scene is not repeated at the start.") { context in
            try context.openNovel()
            try context.openChapter(1)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
          Step("Scroll on", expected: "The scene stands where the text names it, then the letter and the guild's messages.") { context in
            context.app.swipeUp()
          },
          Step("Scroll to the end", expected: "The nested list, the quote, the table, the author's note and the footnote.") { context in
            context.app.swipeUp()
            context.app.swipeUp()
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldFormatAChapter() throws {
      try Flow(
        id: "novelforge.rich.format-bar", title: "The format bar inserts a panel and a table the chapter then shows", app: NovelForgeFlows.app,
        tags: ["chapters", "editor", "rich"],
        launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Edit the chapter", expected: "The format bar stands above the keyboard.", audit: .skip, coverageExemptions: NovelForgeFlows.keyboardTip) { context in
            try context.openNovel()
            try context.openChapter(1)
            try context.tap(ChapterAccessibilityID.readerEdit)
            let body = try context.waitFor(ChapterAccessibilityID.editorBody)
            body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 24)).tap()
            try context.waitFor(ChapterAccessibilityID.editorFormat("system-panel"))
          },
          Step("Insert a system panel", expected: "A panel's fence with its text selected.", audit: .skip, coverageExemptions: NovelForgeFlows.keyboardTip) { context in
            try context.tap(ChapterAccessibilityID.editorFormat("system-panel"))
            try context.waitUntil("the panel to be in the text") { (context.element(ChapterAccessibilityID.editorBody).value as? String)?.contains("```system") == true }
          },
          Step("Open the insert menu", expected: "Letter, messages, scene break, quote, list, footnote and note.", audit: .skip, coverageExemptions: NovelForgeFlows.keyboardTip) {
            context in
            try context.tap(ChapterAccessibilityID.editorInsertMenu)
            try context.waitFor(ChapterAccessibilityID.editorInsert("letter"))
          },
          Step("Insert a letter", expected: "The letter follows the panel, not inside it.", audit: .skip, coverageExemptions: NovelForgeFlows.keyboardTip) { context in
            try context.tap(ChapterAccessibilityID.editorInsert("letter"))
            try context.waitUntil("the letter to be in the text") { (context.element(ChapterAccessibilityID.editorBody).value as? String)?.contains("```\n\n```letter") == true }
          },
          Step("Finish editing", expected: "The chapter shows the panel and the letter.") { context in
            try context.tap(ChapterAccessibilityID.editorDone)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldPlaceASceneImage() throws {
      try Flow(
        id: "novelforge.rich.place-image", title: "A scene image moves from the chapter's start to the place chosen", app: NovelForgeFlows.app,
        tags: ["chapters", "images", "rich"],
        launch: NovelForgeFlows.rich, devices: [.phone],
        steps: [
          Step("Open chapter 2", expected: "Its scene has no place yet, so it stands at the start.") { context in
            try context.openNovel()
            try context.openChapter(2)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
          Step("Choose the image", expected: "The sheet lists the chapter's scene with its caption.") { context in
            try context.tap(ChapterAccessibilityID.readerEdit)
            let body = try context.waitFor(ChapterAccessibilityID.editorBody)
            body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 24)).tap()
            try context.tap(ChapterAccessibilityID.editorPlaceImage)
            _ = try context.requireFirst(withPrefix: ImagesAccessibilityID.placeRow(""), because: "chapter 2 has a scene")
          },
          Step("Place it", expected: "The image's line is in the text.", audit: .skip, coverageExemptions: NovelForgeFlows.keyboardTip) { context in
            try context.tapFirst(withPrefix: ImagesAccessibilityID.placeRow(""), because: "the scene can be placed")
            try context.waitUntil("the image to be in the text") { (context.element(ChapterAccessibilityID.editorBody).value as? String)?.contains("](image:") == true }
          },
          Step("Finish editing", expected: "The scene shows once, between the paragraphs.") { context in
            try context.tap(ChapterAccessibilityID.editorDone)
            try context.waitFor(ChapterAccessibilityID.readerEdit)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldShowAPlacesPictures() throws {
      try Flow(
        id: "novelforge.rich.entity-images", title: "A place in the Story Bible has pictures with captions", app: NovelForgeFlows.app, tags: ["story-bible", "images", "rich"],
        launch: NovelForgeFlows.rich, devices: [.phone],
        steps: [
          Step("Open the tower", expected: "The place shows its picture and a way to add more.") { context in
            try context.openNovel()
            try context.tap(NavigationAccessibilityID.compactMore)
            try context.tap(NavigationAccessibilityID.compactMoreStoryBible)
            try context.tap(StoryBibleAccessibilityID.entryRow("entity:harbor_tower"))
            try context.waitFor(ImagesAccessibilityID.portraitAdd)
          },
          Step("Open the picture", expected: "The picture shows whole, with its caption to edit.") { context in
            try context.tapFirst(withPrefix: ImagesAccessibilityID.portraitRow(""), because: "the tower has a picture")
            try context.waitFor(ImagesAccessibilityID.detailCaption)
          },
          Step("Close it", expected: "The place shows again.") { context in
            try context.tap(ImagesAccessibilityID.detailCancel)
            try context.waitForAbsence(ImagesAccessibilityID.detailCaption)
          },
        ]
      ).run(in: self)
    }
  }
#endif
