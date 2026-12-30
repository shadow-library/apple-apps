import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class ReaderLibraryTourFlows: XCTestCase {
  @MainActor
  func testShouldShowEveryLibraryScreen() throws {
    try Flow(
      id: "reader.tour.library", title: "Every library screen renders", app: ReaderFlows.app, tags: ["tour", "library"], launch: ReaderFlows.library,
      steps: [
        Step("Library grid", expected: "Both downloaded novels show as covers with their titles and chapter counts.") { context in
          try context.waitFor(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
        },
        Step("Novel options", expected: "A sheet offers the novel's details, its status, following, shelves and removal.") { context in
          try context.tap(LibraryAccessibilityID.options(novel: ReaderFlows.harborLights))
          try context.waitFor(LibraryAccessibilityID.optionsRemoveDownload)
        },
        Step("Mark as finished", expected: "The sheet now offers to mark the novel as being read, and does.") { context in
          try context.tap(LibraryAccessibilityID.optionsFinish)
          try context.tap(LibraryAccessibilityID.optionsReading)
          try context.waitFor(LibraryAccessibilityID.optionsFinish)
          try context.tap(LibraryAccessibilityID.optionsClose)
          try context.waitForAbsence(LibraryAccessibilityID.optionsClose)
        },
        Step("View menu", expected: "The menu offers sorting, the grid or list layout, shelves and storage.") { context in
          try context.tap(LibraryAccessibilityID.viewMenu)
          try context.waitFor(LibraryAccessibilityID.layoutOption(key: "list"))
        },
        Step("List layout", expected: "The novels show as rows with their covers.") { context in
          try context.tapMenuItem(LibraryAccessibilityID.layoutOption(key: "list"))
          try context.waitFor(LibraryAccessibilityID.listRow(novel: ReaderFlows.harborLights))
        },
        Step("Manage shelves", expected: "The sheet offers to add a shelf and says there are none yet.") { context in
          try context.tap(LibraryAccessibilityID.viewMenu)
          try context.tapMenuItem(LibraryAccessibilityID.manageShelves)
          try context.waitFor(LibraryAccessibilityID.shelvesName)
        },
        Step("Storage", expected: "Storage lists each downloaded novel's size and the search index.") { context in
          try context.tap(LibraryAccessibilityID.shelvesDone)
          try context.waitForAbsence(LibraryAccessibilityID.shelvesName)
          try context.tap(LibraryAccessibilityID.viewMenu)
          try context.tapMenuItem(LibraryAccessibilityID.storage)
          try context.waitFor(StorageAccessibilityID.total)
        },
        Step("Novel page", expected: "Harbor Lights shows its cover, status, reading button and chapters.") { context in
          try context.goBack()
          try context.openBookDetails(of: ReaderFlows.harborLights)
          try context.reveal(LibraryAccessibilityID.chapterRow(chapter: "c1"))
        },
        Step("Details", expected: "The novel's details: publication, status, rating, follow and shelves.") { context in
          try context.chooseSegment(1, of: LibraryAccessibilityID.novelSection)
          try context.waitFor(LibraryAccessibilityID.novelStatus)
        },
        Step("Gallery", expected: "The novel has no pictures, and says so.") { context in
          try context.chooseSegment(2, of: LibraryAccessibilityID.novelSection)
          try context.waitFor(LibraryAccessibilityID.novelNoImages)
        },
        Step("Notes", expected: "The novel has no bookmarks yet, and says so.") { context in
          try context.chooseSegment(3, of: LibraryAccessibilityID.novelSection)
          try context.waitFor(LibraryAccessibilityID.novelNoBookmarks)
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class ReaderReadingTourFlows: XCTestCase {
  @MainActor
  func testShouldShowEveryReadingScreen() throws {
    try Flow(
      id: "reader.tour.reading", title: "The reader and its sheets render", app: ReaderFlows.app, tags: ["tour", "reading"], launch: ReaderFlows.library,
      steps: [
        Step("Read", expected: "Tapping the cover opens the chapter last read, or the first.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
          try context.waitFor(ReaderAccessibilityID.screen)
        },
        Step("Controls", expected: "The reading controls show over the chapter.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.showReaderControls()
        },
        Step("Contents", expected: "Contents lists the chapters, marking the one being read.") { context in
          try context.tap(ReaderAccessibilityID.contents)
          try context.waitFor(ReaderAccessibilityID.contentsClose)
        },
        Step("Bookmarks", expected: "Bookmarks says there are none and offers to add one.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.tap(ReaderAccessibilityID.contentsClose)
          try context.waitForAbsence(ReaderAccessibilityID.contentsClose)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.bookmarks)
          try context.waitFor(ReaderAccessibilityID.bookmarksDone)
        },
        Step("Add a bookmark", expected: "The sheet asks for an optional note, with Save and Cancel.") { context in
          try context.tap(ReaderAccessibilityID.bookmarksAdd)
          try context.waitFor(ReaderAccessibilityID.addBookmarkSave)
        },
        Step("Appearance", expected: "Appearance offers themes, type, spacing and the reading mode.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.tap(ReaderAccessibilityID.addBookmarkCancel)
          try context.waitForAbsence(ReaderAccessibilityID.addBookmarkSave)
          if context.exists(ReaderAccessibilityID.bookmarksDone) { try context.tap(ReaderAccessibilityID.bookmarksDone) }
          try context.waitForAbsence(ReaderAccessibilityID.bookmarksDone)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.appearance)
          try context.waitFor(ReaderAccessibilityID.appearanceDone)
        },
        Step("Close the reader", expected: "The Library shows again.") { context in
          try context.tap(ReaderAccessibilityID.appearanceDone)
          try context.waitForAbsence(ReaderAccessibilityID.appearanceDone)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.close)
          try context.waitFor(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class ReaderChapterPullFlows: XCTestCase {
  @MainActor
  func testShouldPullToTheNeighbouringChapters() throws {
    try Flow(
      id: "reader.chapter.pull", title: "A long pull past a chapter's edge opens its neighbour", app: ReaderFlows.app, tags: ["reading"], launch: ReaderFlows.library,
      devices: [.phone],
      steps: [
        Step("Read one chapter at a time", expected: "The first chapter shows by itself.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
          try context.waitFor(ReaderAccessibilityID.screen)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.mode)
          try context.tapMenuItem(ReaderAccessibilityID.modeOption("chapter"))
        },
        Step("Pull slightly past the end", expected: "The page springs back and the chapter stays.", coverageExemptions: ReaderFlows.chapterText) { context in
          for _ in 0..<FlowContext.lazyScrolls where !context.exists(ReaderAccessibilityID.nextChapterEnd) { context.app.swipeUp() }
          try context.waitFor(ReaderAccessibilityID.nextChapterEnd)
          context.pullPage(by: -0.1)
          try context.showReaderControls()
        } assertions: { context in
          try context.requireEnabled(false, ReaderAccessibilityID.previousChapter, because: "the first chapter still shows")
        },
        Step("Pull far past the end", expected: "The second chapter opens at its start.", coverageExemptions: ReaderFlows.chapterText) { context in
          context.pullPage(by: -0.4)
          try context.showReaderControls()
        } assertions: { context in
          try context.requireEnabled(true, ReaderAccessibilityID.previousChapter, because: "the second chapter shows")
        },
        Step("Pull far past the start", expected: "The first chapter opens at its end.", coverageExemptions: ReaderFlows.chapterText) { context in
          context.pullPage(by: 0.4)
          try context.showReaderControls()
        } assertions: { context in
          try context.requireEnabled(false, ReaderAccessibilityID.previousChapter, because: "the first chapter shows again")
          try context.requirePresent(ReaderAccessibilityID.nextChapterEnd, because: "the chapter opened at its end")
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class ReaderSheetThemeFlows: XCTestCase {
  @MainActor
  func testShouldDrawSheetsInThePagesTheme() throws {
    try Flow(
      id: "reader.sheets.theme", title: "Sheets over a light page are light in a dark app", app: ReaderFlows.app, tags: ["reading", "appearance"],
      launch: ReaderFlows.darkLibrary, devices: [.phone],
      steps: [
        Step("Choose Paper", expected: "The page and the Appearance sheet turn light at once.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
          try context.waitFor(ReaderAccessibilityID.screen)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.appearance)
          try context.tap(ReaderAccessibilityID.theme("paper"))
          try context.requireScreen(.light, because: "the page is Paper")
        },
        Step("Contents", expected: "Dark chapter titles on a light sheet.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.tap(ReaderAccessibilityID.appearanceDone)
          try context.waitForAbsence(ReaderAccessibilityID.appearanceDone)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.contents)
          try context.waitFor(ReaderAccessibilityID.contentsClose)
        },
        Step("Contents at full height", expected: "The sheet stays light.") { context in
          try context.growSheet(from: ReaderAccessibilityID.contentsClose)
          try context.requireScreen(.light, because: "the page is Paper")
        },
        Step("Bookmarks at full height", expected: "The sheet is light.") { context in
          try context.tap(ReaderAccessibilityID.contentsClose)
          try context.waitForAbsence(ReaderAccessibilityID.contentsClose)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.bookmarks)
          try context.growSheet(from: ReaderAccessibilityID.bookmarksDone)
          try context.requireScreen(.light, because: "the page is Paper")
        },
        Step("Add a bookmark", expected: "The sheet over the sheet is light too.") { context in
          try context.tap(ReaderAccessibilityID.bookmarksAdd)
          try context.waitFor(ReaderAccessibilityID.addBookmarkSave)
          try context.requireScreen(.light, because: "the page is Paper")
        },
        Step("Choose Automatic", expected: "The page and the sheet follow the dark app again.", coverageExemptions: ReaderFlows.chapterText) { context in
          try context.tap(ReaderAccessibilityID.addBookmarkCancel)
          try context.waitForAbsence(ReaderAccessibilityID.addBookmarkSave)
          try context.tap(ReaderAccessibilityID.bookmarksDone)
          try context.waitForAbsence(ReaderAccessibilityID.bookmarksDone)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.appearance)
          try context.tap(ReaderAccessibilityID.theme("system"))
          try context.requireScreen(.dark, because: "Automatic follows the app")
        },
        Step("Back to the library", expected: "The app is dark after a Paper page too.") { context in
          try context.tap(ReaderAccessibilityID.theme("paper"))
          try context.tap(ReaderAccessibilityID.appearanceDone)
          try context.waitForAbsence(ReaderAccessibilityID.appearanceDone)
          try context.showReaderControls()
          try context.tap(ReaderAccessibilityID.close)
          try context.waitFor(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
          try context.requireScreen(.dark, because: "only the reader follows the page")
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class ReaderSettingsTourFlows: XCTestCase {
  @MainActor
  func testShouldShowEverySettingsScreen() throws {
    try Flow(
      id: "reader.tour.settings", title: "Every settings screen renders", app: ReaderFlows.app, tags: ["tour", "settings"], launch: ReaderFlows.catalog,
      steps: [
        Step("Settings", expected: "Settings lists appearance, catalogs, updates, storage, sync and about.") { context in
          try context.open("settings")
          try context.waitFor(SettingsAccessibilityID.sources)
        },
        Step("Catalogs", expected: "The sample catalog is listed, with Add Catalog.") { context in
          try context.tap(SettingsAccessibilityID.sources)
          try context.waitFor(SettingsAccessibilityID.sourcesAdd)
        },
        Step("A catalog", expected: "The catalog's name, address, novel count, token and removal.") { context in
          try context.tapFirstRow(startingWith: "\(SettingsAccessibilityID.sourceRowBase).row.")
          try context.waitFor(SettingsAccessibilityID.sourceName)
        },
        Step("Add Catalog", expected: "The sheet asks for the catalog's address, a name and a token, with Test and its own Add and Cancel.") { context in
          try context.goBack()
          try context.tap(SettingsAccessibilityID.sourcesAdd)
          try context.waitFor(SettingsAccessibilityID.addAddress)
        },
        Step("Updates", expected: "Update settings and the novels followed.") { context in
          try context.tap(SettingsAccessibilityID.addCancel)
          try context.waitForAbsence(SettingsAccessibilityID.addAddress)
          try context.goBack()
          try context.tap(SettingsAccessibilityID.updates)
          try context.waitFor(SettingsAccessibilityID.wifiOnly)
        },
        Step("Storage", expected: "Storage says nothing is downloaded yet.") { context in
          try context.goBack()
          try context.reveal(SettingsAccessibilityID.storage).tap()
          try context.waitFor(StorageAccessibilityID.total)
        },
        Step("About", expected: "About shows the app, its version and what leaves the device.") { context in
          try context.goBack()
          try context.reveal(SettingsAccessibilityID.about).tap()
          try context.waitFor(ShellAccessibilityID.aboutAcknowledgements.rawValue)
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class ReaderBrowseTourFlows: XCTestCase {
  @MainActor
  func testShouldShowBrowseAndSearch() throws {
    try Flow(
      id: "reader.tour.browse", title: "Browse, a catalog novel and search render", app: ReaderFlows.app, tags: ["tour", "browse"], launch: ReaderFlows.catalog,
      steps: [
        Step("Browse", expected: "The sample catalog's novels in one list, the latest update first, under a row of filters.") { context in
          try context.open("browse")
          try context.waitFor(BrowseAccessibilityID.allSection)
        },
        Step("Browse menu", expected: "The menu offers to add a catalog and to refresh.") { context in
          try context.tap(BrowseAccessibilityID.menu)
          try context.waitFor(BrowseAccessibilityID.addCatalog)
          try context.tapMenuItem(BrowseAccessibilityID.refresh)
        },
        Step("Order", expected: "The novels can be ordered by latest update, title, chapters and words.") { context in
          try context.tapFilter(BrowseAccessibilityID.filterSort)
          try context.tapMenuItem(BrowseAccessibilityID.sortOption("title"))
          try context.waitFor(BrowseAccessibilityID.clearFilters)
        },
        Step("Genres", expected: "Each genre shows how many novels have it, with the tags in a row of their own.") { context in
          try context.tapFilter(BrowseAccessibilityID.genres)
          try context.waitFor(BrowseAccessibilityID.genreApply)
        },
        Step("Filter by genre", expected: "Only Harbor Lights, the adventure, is listed, and the Genre filter names it.") { context in
          try context.tap(BrowseAccessibilityID.genreOption("Adventure"))
          try context.tap(BrowseAccessibilityID.genreApply)
          try context.waitForAbsence(BrowseAccessibilityID.genreApply)
          try context.waitUntil("Harbor Lights to be listed") { context.catalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.harborLights).exists }
          try context.waitUntil("The Glass Stair to be left out") { !context.catalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.glassStair).exists }
        },
        Step("A catalog novel", expected: "The Glass Stair's page offers a download and to follow it.") { context in
          try context.tapFilter(BrowseAccessibilityID.clearFilters)
          try context.waitFor(BrowseAccessibilityID.allSection)
          try context.tapCatalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.glassStair, because: "the catalog lists it")
          try context.waitFor(BrowseAccessibilityID.novelDownload)
        },
        Step("Search", expected: "Search explains what it looks through and its index.") { context in
          try context.open("search")
          try context.waitFor(SearchAccessibilityID.prompt)
        },
        Step("Search the catalogs", expected: "Searching the catalogs for “glass” finds The Glass Stair.", coverageExemptions: ReaderFlows.activeSearch) { context in
          try context.searchFor("glass")
          try context.chooseSegment(1, of: SearchAccessibilityID.scope)
          try context.waitUntil("a catalog result") { context.firstRow(startingWith: "\(SearchAccessibilityID.catalogRowBase).row.").exists }
        },
      ]
    ).run(in: self)
  }
}
