#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class ReaderRichContentFlows: XCTestCase {
    @MainActor
    func testShouldShowTheGallery() throws {
      try Flow(
        id: "reader.rich.gallery", title: "Reference pictures are grouped, opened and held back until their chapter", app: ReaderFlows.app, tags: ["library", "gallery"],
        launch: ReaderFlows.richContent, devices: [.phone],
        steps: [
          Step("Open the gallery", expected: "Characters, places and items show with their names, then the scenes; later pictures wait behind a button.") { context in
            try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.emberLedger))
            try context.chooseSegment(2, of: LibraryAccessibilityID.novelSection)
            try context.waitFor(LibraryAccessibilityID.galleryRow(0))
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.galleryRow(3), because: "the pen first appears in the second chapter")
          },
          Step("Open the tower", expected: "The sheet shows the tower's picture whole, with its description.") { context in
            try context.reveal(LibraryAccessibilityID.galleryRow(1)).tap()
            try context.waitFor(LibraryAccessibilityID.galleryDescription)
            try context.waitFor(LibraryAccessibilityID.galleryPictureRow(0))
          },
          Step("Zoom in", expected: "The picture fills the screen and can be magnified.") { context in
            try context.tap(LibraryAccessibilityID.galleryPictureRow(0))
            try context.waitFor(ReaderAccessibilityID.zoomImage)
          },
          Step("Show later chapters", expected: "The pen joins the items and the button is gone.") { context in
            try context.confirmSheet(ReaderAccessibilityID.zoomClose)
            try context.confirmSheet(LibraryAccessibilityID.galleryClose)
            try context.reveal(LibraryAccessibilityID.galleryShowLater).tap()
            try context.waitForAbsence(LibraryAccessibilityID.galleryShowLater)
            try context.reveal(LibraryAccessibilityID.galleryRow(3))
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldShowTheWiki() throws {
      try Flow(
        id: "reader.rich.wiki", title: "The wiki knows what the chapters read so far have told", app: ReaderFlows.app, tags: ["library", "reading", "wiki"],
        launch: ReaderFlows.richContent, devices: [.phone],
        steps: [
          Step("Open the wiki", expected: "The world comes first, then Mara with her picture; the blank line of chapter 2 is missing.") { context in
            try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.emberLedger))
            try context.chooseSegment(3, of: LibraryAccessibilityID.novelSection)
            try context.waitFor(LibraryAccessibilityID.wikiRow("mara"))
            try context.requirePresent(LibraryAccessibilityID.wikiSearch, because: "a long wiki is searched")
          },
          Step("Open Mara", expected: "Eleven names signed, and nothing of the twelfth.") { context in
            try context.tap(LibraryAccessibilityID.wikiRow("mara"))
          },
          Step("Start reading", expected: "The first chapter, with a wiki button among the controls.", coverageExemptions: ReaderFlows.chapterText) { context in
            try context.tap(LibraryAccessibilityID.novelStart)
            try context.waitFor(ReaderAccessibilityID.screen)
            if context.exists(ReaderAccessibilityID.tapZoneHint) { try context.tap(ReaderAccessibilityID.tapZoneHint) }
            try context.waitForAbsence(ReaderAccessibilityID.tapZoneHint)
            try context.showReaderControls()
          },
          Step("Open the wiki over the page", expected: "The same entries in a sheet.") { context in
            try context.tap(ReaderAccessibilityID.wiki)
            try context.waitFor(LibraryAccessibilityID.wikiRow("mara"))
            try context.tap(LibraryAccessibilityID.wikiRow("mara"))
          },
          Step("Close it", expected: "The page is where it was.", coverageExemptions: ReaderFlows.chapterText) { context in
            try context.confirmSheet(ReaderAccessibilityID.wikiDone)
            try context.waitFor(ReaderAccessibilityID.screen)
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldReadTablesAndPanels() throws {
      try Flow(
        id: "reader.rich.chapter", title: "A chapter's tables, panels, letters, chats and scenes render in both modes", app: ReaderFlows.app, tags: ["reading", "rich"],
        launch: ReaderFlows.richContent, devices: [.phone],
        steps: [
          Step(
            "Start reading", expected: "Styled text, then the status window with its table; the placed scene does not repeat at the start.",
            coverageExemptions: ReaderFlows.chapterText
          ) { context in
            try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.emberLedger))
            try context.tap(LibraryAccessibilityID.novelStart)
            try context.waitFor(ReaderAccessibilityID.screen)
            if context.exists(ReaderAccessibilityID.tapZoneHint) { try context.tap(ReaderAccessibilityID.tapZoneHint) }
            try context.waitForAbsence(ReaderAccessibilityID.tapZoneHint)
          },
          Step("Scroll on", expected: "The scene stands where the text names it, then the letter and the guild's messages.", coverageExemptions: ReaderFlows.chapterText) {
            context in
            context.app.swipeUp()
          },
          Step("Scroll to the end", expected: "The nested list, the plain table, the author's note and the footnote.", coverageExemptions: ReaderFlows.chapterText) { context in
            context.app.swipeUp()
            context.app.swipeUp()
          },
          Step("Read by pages", expected: "The same chapter in pages, at the same place.", coverageExemptions: ReaderFlows.chapterText) { context in
            try context.showReaderControls()
            try context.tap(ReaderAccessibilityID.mode)
            try context.tapMenuItem(ReaderAccessibilityID.modeOption("paged"))
            try context.waitFor(ReaderAccessibilityID.screen)
          },
          Step("Turn back", expected: "A page before, with no controls over it.", coverageExemptions: ReaderFlows.chapterText) { context in
            context.app.swipeRight()
          },
          Step("Turn back again", expected: "The page before that; a panel cut by the page stays open at the cut.", coverageExemptions: ReaderFlows.chapterText) { context in
            context.app.swipeRight()
          },
          Step("Turn back once more", expected: "The page before that.", coverageExemptions: ReaderFlows.chapterText) { context in
            context.app.swipeRight()
          },
          Step("Go to the next chapter", expected: "Its first page, not a spinner.", coverageExemptions: ReaderFlows.chapterText) { context in
            try context.showReaderControls()
            try context.tap(ReaderAccessibilityID.nextChapter)
          } assertions: { context in
            try context.waitUntil("the second chapter's first page to be on screen") {
              context.element(ReaderAccessibilityID.pageNumber(0)).exists && context.element(ReaderAccessibilityID.pageNumber(0)).isHittable
            }
          },
        ]
      ).run(in: self)
    }
  }
#endif
