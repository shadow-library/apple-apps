#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class ReaderLibraryFlows: XCTestCase {
    @MainActor
    func testShouldImportANovelAndReadIt() throws {
      try Flow(
        id: "reader.library.import", title: "A novel file opened at launch is reviewed, imported and read", app: ReaderFlows.app, tags: ["library", "import"],
        launch: ReaderFlows.importReview, devices: [.phone],
        steps: [
          Step("Launch with a novel file", expected: "The import review counts the novel's two chapters, with its own Import and Cancel.") { context in
            try context.waitFor(ImportAccessibilityID.reviewConfirm)
          } assertions: { context in
            try context.requirePresent(ImportAccessibilityID.reviewCancel, because: "the review has its own Cancel")
            try context.requirePresent(ImportAccessibilityID.reviewChapterCount, because: "a first import counts its chapters")
          },
          Step("Import it", expected: "The novel's page opens in the library, offering to start reading.") { context in
            try context.confirmSheet(ImportAccessibilityID.reviewConfirm)
            try context.waitFor(LibraryAccessibilityID.novelStart)
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.chapterRow(chapter: "c1"), because: "the page lists the imported chapters")
          },
          Step("Start reading", expected: "The reader opens on the first chapter.", coverageExemptions: ReaderFlows.chapterText) { context in
            try context.tap(LibraryAccessibilityID.novelStart)
            try context.waitFor(ReaderAccessibilityID.screen)
          } assertions: { context in
            try context.requireAbsent(ReaderAccessibilityID.notOnDevice, because: "the chapters were downloaded by the import")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldFindDownloadedNovelsInTheLibraryAndSearch() throws {
      try Flow(
        id: "reader.library.downloaded", title: "Downloaded novels are listed and searchable", app: ReaderFlows.app, tags: ["library", "search"],
        launch: ReaderFlows.library, devices: [.phone],
        steps: [
          Step("Launch with two downloaded novels", expected: "The library lists both.") { context in
            try context.waitFor(LibraryAccessibilityID.gridRow(novel: ReaderFlows.glassStair))
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights), because: "the scenario downloaded both novels")
          },
          Step("Open a novel", expected: "Its page lists its chapters.") { context in
            try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
            try context.waitFor(LibraryAccessibilityID.chapterRow(chapter: "c2"))
          },
          Step("Mark it as finished", expected: "The page's menu holds the library's commands, and now offers to mark it as being read.") { context in
            try context.tap(LibraryAccessibilityID.novelMenu)
            try context.tapMenuItem(LibraryAccessibilityID.menuFinish)
            try context.tap(LibraryAccessibilityID.novelMenu)
            try context.waitFor(LibraryAccessibilityID.menuReading)
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.menuRemoveDownload, because: "the novel is on this device")
            try context.requirePresent(LibraryAccessibilityID.menuRemove, because: "the novel can leave the library from its page")
            try context.tapMenuItem(LibraryAccessibilityID.menuReading)
          },
          Step("Open Search", expected: "Search says every downloaded chapter is searchable.") { context in
            try context.open("search")
            try context.waitFor(SearchAccessibilityID.indexComplete)
          } assertions: { context in
            try context.requireAbsent(SearchAccessibilityID.rebuildProgress, because: "the scenario indexed what it downloaded")
          },
        ]
      ).run(in: self)
    }
  }

  nonisolated final class ReaderCatalogFlows: XCTestCase {
    @MainActor
    func testShouldUpdateANovelFromItsCatalogPage() throws {
      try Flow(
        id: "reader.catalog.update", title: "A downloaded novel is updated from its page in Browse", app: ReaderFlows.app, tags: ["catalog", "browse", "updates"],
        launch: ReaderFlows.updateAvailable, devices: [.phone],
        steps: [
          Step("Open the novel in Browse", expected: "The Glass Stair is on this device, and the page offers its newer version.") { context in
            try context.open("browse")
            try context.waitFor(BrowseAccessibilityID.allSection)
            try context.tapCatalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.glassStair, because: "the catalog lists it")
            try context.waitFor(BrowseAccessibilityID.novelOnDevice)
            try context.waitFor(BrowseAccessibilityID.novelUpdate)
          },
          Step("Update it", expected: "The offer is gone and the novel is still on this device.") { context in
            try context.tap(BrowseAccessibilityID.novelUpdate)
            try context.waitForAbsence(BrowseAccessibilityID.novelUpdate, timeout: 30)
            try context.waitForAbsence(BrowseAccessibilityID.novelProgress, timeout: 30)
            try context.waitFor(BrowseAccessibilityID.novelOnDevice)
          } assertions: { context in
            try context.requireAbsent(BrowseAccessibilityID.novelFailure, because: "the stub catalog served every file")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldDownloadANovelFromTheCatalog() throws {
      try Flow(
        id: "reader.catalog.download", title: "A novel is downloaded from the sample catalog", app: ReaderFlows.app, tags: ["catalog", "browse"],
        launch: ReaderFlows.catalog, devices: [.phone],
        steps: [
          Step("Open Browse", expected: "Browse refreshes the sample catalog and lists its novels.") { context in
            try context.open("browse")
            try context.waitFor(BrowseAccessibilityID.allSection)
          } assertions: { context in
            try context.waitUntil("Harbor Lights to be listed") { context.catalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.harborLights).exists }
          },
          Step("Open Harbor Lights", expected: "Its page offers a download.") { context in
            try context.tapCatalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.harborLights, because: "the catalog lists it")
            try context.waitFor(BrowseAccessibilityID.novelDownload)
          },
          Step("Download it", expected: "The page says the novel is on this device and offers to open it in the library.") { context in
            try context.tap(BrowseAccessibilityID.novelDownload)
            try context.waitFor(BrowseAccessibilityID.novelOnDevice, timeout: 30)
          } assertions: { context in
            try context.requireAbsent(BrowseAccessibilityID.novelFailure, because: "the stub catalog served every file")
          },
          Step("Open it in the library", expected: "The library's page for the novel lists its chapters.") { context in
            try context.tap(BrowseAccessibilityID.novelOpen)
            try context.waitFor(LibraryAccessibilityID.chapterRow(chapter: "c1"))
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldCancelADownloadFromItsOwnRow() throws {
      try Flow(
        id: "reader.catalog.cancel", title: "A download under way is canceled beside its progress bar", app: ReaderFlows.app, tags: ["catalog", "browse"],
        launch: ReaderFlows.heldDownload, devices: [.phone],
        steps: [
          Step("Open a novel with a long title, genres and tags", expected: "Its page offers a download, and lists its genres and its tags as two headed groups.") { context in
            try context.open("browse")
            try context.waitFor(BrowseAccessibilityID.allSection)
            try context.tapCatalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.tideArchive, because: "the catalog lists it")
            try context.waitFor(BrowseAccessibilityID.novelDownload)
          } assertions: { context in
            let genre = try context.waitFor(BrowseAccessibilityID.novelGenre("Fantasy"))
            let tag = try context.waitFor(BrowseAccessibilityID.novelTag("slow burn"))
            guard genre.frame.maxY < tag.frame.minY else { throw FlowExpectationFailure("The tags don't follow the genres", file: #filePath, line: #line) }
          },
          Step("Start a download that never finishes", expected: "The progress and its Cancel button share a row, and Cancel is large enough to tap.") { context in
            try context.tap(BrowseAccessibilityID.novelDownload)
            try context.waitFor(BrowseAccessibilityID.novelCancel)
          } assertions: { context in
            let progress = try context.waitFor(BrowseAccessibilityID.novelProgress).frame
            let cancel = try context.waitFor(BrowseAccessibilityID.novelCancel).frame
            guard cancel.minX >= progress.maxX, cancel.minY < progress.maxY, cancel.maxY > progress.maxY else {
              throw FlowExpectationFailure("Cancel at \(cancel) is not beside the progress bar at \(progress)", file: #filePath, line: #line)
            }
            guard cancel.width >= 44, cancel.height >= 44 else {
              throw FlowExpectationFailure("Cancel is \(cancel.size), under 44 points", file: #filePath, line: #line)
            }
          },
          Step("Cancel it", expected: "The page offers the download again.") { context in
            try context.tap(BrowseAccessibilityID.novelCancel)
            try context.waitFor(BrowseAccessibilityID.novelDownload)
          } assertions: { context in
            try context.requireAbsent(BrowseAccessibilityID.novelProgress, because: "the download was canceled")
            try context.requireAbsent(BrowseAccessibilityID.novelFailure, because: "canceling is not a failure")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldDownloadAnAvailableUpdate() throws {
      try Flow(
        id: "reader.updates.apply", title: "A new chapter is found and downloaded from Updates", app: ReaderFlows.app, tags: ["catalog", "updates"],
        launch: ReaderFlows.updateAvailable, devices: [.phone],
        steps: [
          Step("Open Updates from the library", expected: "Updates lists the followed novel.") { context in
            try context.tap(LibraryAccessibilityID.updates)
            try context.waitFor(UpdatesAccessibilityID.checkNow)
          },
          Step("Check now", expected: "The catalog's second revision shows as an update.") { context in
            try context.tap(UpdatesAccessibilityID.checkNow)
            try context.waitFor(UpdatesAccessibilityID.update(novel: ReaderFlows.glassStair), timeout: 30)
          },
          Step("Update it", expected: "The new chapter downloads and the novel no longer offers an update.") { context in
            try context.tap(UpdatesAccessibilityID.update(novel: ReaderFlows.glassStair))
            try context.waitForAbsence(UpdatesAccessibilityID.update(novel: ReaderFlows.glassStair), timeout: 30)
          } assertions: { context in
            try context.requireAbsent(UpdatesAccessibilityID.failure(novel: ReaderFlows.glassStair), because: "the stub catalog served the new chapter")
          },
        ]
      ).run(in: self)
    }
  }
#endif
