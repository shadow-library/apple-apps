import Foundation
import ShadowStore
import ShadowSync
import Testing

@testable import ReaderCore

@Suite("Content importer", TestTimeLimit.standard)
struct ContentImporterTests {
  private typealias Fixture = ReaderStoreFixture

  private struct Stop: Sendable {
    let at: ImportStage

    func importer(_ stores: ReaderStores) -> ContentImporter {
      ContentImporter(stores: stores) { stage async throws(ContentWriteError) in
        if stage == at { throw .store(.database("stopped at \(stage)")) }
      }
    }
  }

  private func expectFailure(_ code: String, _ body: () async throws -> Void) async {
    do {
      try await body()
      Issue.record("expected \(code)")
    } catch {
      #expect((error as? ContentWriteError)?.code == code)
    }
  }

  @Test func shouldAddANovelWithItsChaptersImagesWorkAndStatus() async throws {
    try await ImportHarness.withStores { harness in
      let fixture = NovelFixture()
      let package = try fixture.package()
      let preview = try await harness.importer.preview(package)
      #expect(!preview.isUpdate)
      #expect(preview.previousRevision == nil)
      #expect((preview.newCount, preview.changedCount, preview.removedCount, preview.sameCount) == (2, 0, 0, 0))
      #expect(!preview.usesNumberIdentity)
      #expect(preview.title == "Salt & Static")
      #expect(preview.cover?.data == FixtureImages.png)
      let imageBytes = FixtureImages.png.count + FixtureImages.jpeg.count + FixtureImages.gif.count
      #expect(preview.bytesToStore == package.chapters.reduce(0) { $0 + $1.markdown.count } + imageBytes + FixtureImages.png.count)

      let outcome = try await harness.importer.apply(package, preview: preview)
      #expect(outcome.stored == [try Fixture.chapter("chapter-1"), try Fixture.chapter("chapter-2")])
      #expect(outcome.blobsPut == 6)
      #expect(try await harness.text("chapter-2") == fixture.chapters[1].text)

      let book = try #require(try await harness.book())
      #expect(book.record.chapters == outcome.stored)
      #expect(book.record.revision == package.revision)
      #expect(book.record.publicationStatus == .known(.ongoing))
      let listing = try await harness.reads.listing(of: package.novel)
      #expect(listing.chapters.map(\.isInSource) == [true, true])
      #expect(listing.images.map(\.role) == [.known(.character), .known(.cover), .known(.scene)])
      #expect(listing.images.first { $0.role == .known(.scene) }?.chapter == (try Fixture.chapter("chapter-2")))
      let cover = try #require(listing.images.first { $0.role == .known(.cover) })
      #expect(try await harness.reads.data(of: cover) == FixtureImages.png)

      let work = try #require(try await harness.work())
      #expect(!work.isRemoved)
      #expect(work.record.title == "Salt & Static")
      #expect(work.record.chapterCount == 2)
      #expect(work.record.revision == package.revision)
      #expect(work.record.tags == ["sci-fi", "sea"])
      let thumb = try #require(work.record.coverThumb)
      #expect(try await harness.stores.blobs(.main).localURL(of: thumb) != nil)
      let status = try await harness.stores.main.read { transaction in try ReadingStatusRecord.read(key: .status(package.novel), in: transaction) }.entry
      #expect(status?.record.status == .known(.reading))
    }
  }

  @Test func shouldStoreAndWriteNothingWhenTheSameFileIsImportedAgain() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let content = try await harness.pendingChanges(.content)
      let main = try await harness.pendingChanges(.main)
      let (preview, outcome) = try await harness.add(NovelFixture())
      #expect(preview.isUpdate)
      #expect((preview.newCount, preview.changedCount, preview.removedCount, preview.sameCount) == (0, 0, 0, 2))
      #expect(preview.bytesToStore == 0)
      #expect(!preview.hasChanges)
      #expect(outcome.blobsPut == 0)
      #expect(outcome.stored.isEmpty)
      #expect(try await harness.pendingChanges(.content) == content)
      #expect(try await harness.pendingChanges(.main) == main)
    }
  }

  @Test func shouldStoreOnlyTheChaptersAnUpdateAdds() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let next = NovelFixture().with { $0.chapters.append(.numbered(3, "# Landfall\n\nThe shore at last.")) }
      let (preview, outcome) = try await harness.add(next)
      #expect(preview.isUpdate)
      #expect((preview.newCount, preview.changedCount, preview.removedCount, preview.sameCount) == (1, 0, 0, 2))
      #expect(preview.bytesToStore == next.chapters[2].text.utf8.count)
      #expect(outcome.stored == [try Fixture.chapter("chapter-3")])
      #expect(outcome.blobsPut == 1)
      #expect(try await harness.book()?.record.chapters.map(\.text) == ["chapter-1", "chapter-2", "chapter-3"])
      #expect(try await harness.work()?.record.chapterCount == 3)
    }
  }

  @Test func shouldReplaceAnEditedChapterUnderItsOwnIdentity() async throws {
    try await ImportHarness.withStores { harness in
      let (_, first) = try await harness.add(NovelFixture())
      let edited = NovelFixture().with { $0.chapters[1].text = "# Static\n\nThe radio hissed at dusk." }
      let (preview, outcome) = try await harness.add(edited)
      #expect((preview.newCount, preview.changedCount, preview.sameCount) == (0, 1, 1))
      #expect(outcome.stored == [try Fixture.chapter("chapter-2")])
      #expect(try await harness.text("chapter-2") == edited.chapters[1].text)
      let listing = try await harness.reads.listing(of: try Fixture.novel())
      #expect(listing.chapters.map(\.record.revision) == [first.revision, outcome.revision])
    }
  }

  @Test func shouldKeepAChapterTheSourceDroppedAndFlagIt() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let (preview, outcome) = try await harness.add(NovelFixture().with { $0.chapters.removeLast() })
      #expect((preview.newCount, preview.changedCount, preview.removedCount, preview.sameCount) == (0, 0, 1, 1))
      #expect(outcome.noLongerInSource == [try Fixture.chapter("chapter-2")])
      let listing = try await harness.reads.listing(of: try Fixture.novel())
      #expect(listing.chapters.map(\.record.chapter.text) == ["chapter-1", "chapter-2"])
      #expect(listing.chapters.map(\.noLongerInSource) == [false, true])
      #expect(try await harness.text("chapter-2") == NovelFixture().chapters[1].text)
      #expect(try await harness.work()?.record.chapterCount == 1)

      let (back, _) = try await harness.add(NovelFixture())
      #expect((back.newCount, back.sameCount, back.removedCount) == (0, 2, 0))
      #expect(try await harness.reads.listing(of: try Fixture.novel()).chapters.allSatisfy(\.isInSource))
    }
  }

  @Test func shouldNotCountAChapterAlreadyDroppedAsRemovedAgain() async throws {
    try await ImportHarness.withStores { harness in
      let dropped = NovelFixture().with { $0.chapters.removeLast() }
      try await harness.add(NovelFixture())
      try await harness.add(dropped)
      let (again, outcome) = try await harness.add(dropped)
      #expect((again.newCount, again.changedCount, again.removedCount, again.sameCount) == (0, 0, 0, 1))
      #expect(!again.hasChanges)
      #expect(outcome.noLongerInSource.isEmpty)
      #expect(try await harness.reads.listing(of: try Fixture.novel()).chapters.map(\.noLongerInSource) == [false, true])
    }
  }

  @Test func shouldRefuseAChapterIdThatWouldOverwriteAnotherLiveChapter() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture.old())
      let novel = try Fixture.novel()
      let clash = NovelFixture.old().with {
        $0.chapters = [$0.chapters[1], FixtureChapter(number: 7, title: "Seven", text: "# Seven", id: ChapterIdentity.numbered(1, of: novel).text)]
      }
      await expectFailure("reader_content.chapter_identity_conflict") { _ = try await harness.importer.preview(try clash.package()) }
    }
  }

  @Test func shouldRefuseAPackageWhoseContentContradictsItself() async throws {
    try await ImportHarness.withStores { harness in
      let novel = try Fixture.novel()
      let text = Data("# One".utf8)
      let good = PackageChapter(number: 1, title: "One", sourceID: nil, sha256: .of(text), isVerified: true, words: 2, markdown: text)
      let twice = ReadingPackage(novel: novel, revision: "r1", title: "T", chapters: [good, good])
      await expectFailure("reader_content.invalid_package") { _ = try await harness.importer.preview(twice) }
      let lying = PackageChapter(number: 1, title: "One", sourceID: nil, sha256: .of(Data("other".utf8)), isVerified: true, words: 1, markdown: text)
      await expectFailure("reader_content.invalid_package") { _ = try await harness.importer.preview(ReadingPackage(novel: novel, revision: "r1", title: "T", chapters: [lying])) }
      let bytes = Data([0xFF, 0xFE, 0x00])
      let binary = PackageChapter(number: 1, title: "One", sourceID: nil, sha256: .of(bytes), isVerified: true, words: 1, markdown: bytes)
      await expectFailure("reader_content.invalid_package") { _ = try await harness.importer.preview(ReadingPackage(novel: novel, revision: "r1", title: "T", chapters: [binary])) }

      let valid = ReadingPackage(novel: novel, revision: "r1", title: "T", chapters: [good])
      let preview = try await harness.importer.preview(valid)
      let swapped = PackageChapter(number: 1, title: "One", sourceID: nil, sha256: .of(text), isVerified: true, words: 2, markdown: Data("# Two".utf8))
      let forged = ReadingPackage(novel: novel, revision: "r1", title: "T", chapters: [swapped])
      await expectFailure("reader_content.preview_mismatch") { _ = try await harness.importer.apply(forged, preview: preview) }
    }
  }

  @Test func shouldMatchAnOldFileByChapterNumberAndKeepThoseIdentitiesWhenIdsArrive() async throws {
    try await ImportHarness.withStores { harness in
      let old = NovelFixture.old()
      let (preview, outcome) = try await harness.add(old)
      #expect(preview.usesNumberIdentity)
      #expect(preview.warnings.contains(.usesNumberIdentity))
      let novel = try Fixture.novel()
      #expect(outcome.stored == [ChapterIdentity.numbered(1, of: novel), ChapterIdentity.numbered(2, of: novel)])

      let edited = old.with { $0.chapters[0].text += " Twice." }
      let (again, revised) = try await harness.add(edited)
      #expect(again.usesNumberIdentity)
      #expect((again.changedCount, again.sameCount) == (1, 1))
      #expect(revised.stored == [ChapterIdentity.numbered(1, of: novel)])

      let (current, _) = try await harness.add(NovelFixture().with { $0.chapters[0].text = edited.chapters[0].text })
      #expect(current.usesNumberIdentity)
      #expect((current.newCount, current.changedCount, current.sameCount) == (0, 0, 2))
      #expect(try await harness.book()?.record.chapters == outcome.stored)
    }
  }

  @Test func shouldLeaveTheStatusAndProgressOfAWorkAlreadyInTheLibrary() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let progress = try Fixture.progress(chapter: "chapter-2")
      _ = try await harness.stores.main.write { transaction in
        try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.status = .known(.finished) }
        try progress.create(in: &transaction)
        try WorkRecord.edit(key: .work(novel), in: &transaction) { $0.followed = true }
      }
      try await harness.add(NovelFixture().with { $0.chapters.append(.numbered(3, "# Three")) })
      let (status, stored) = try await harness.stores.main.read { transaction in
        (try ReadingStatusRecord.read(key: .status(novel), in: transaction).entry, try ReadingProgressRecord.read(progress.ref, in: transaction).entry)
      }
      #expect(status?.record.status == .known(.finished))
      #expect(stored?.record == progress)
      #expect(try await harness.work()?.record.followed == true)
    }
  }

  @Test func shouldRestoreAWorkRemovedFromTheLibrary() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      _ = try await harness.stores.main.write { transaction in try WorkRecord.remove(ReaderKey.work(try Fixture.novel()).ref, in: &transaction) }
      #expect(try await harness.work()?.isRemoved == true)
      let (preview, _) = try await harness.add(NovelFixture())
      #expect(!preview.isUpdate)
      #expect(try await harness.work()?.isRemoved == false)
    }
  }

  @Test func shouldLeaveThePreviousRevisionReadableWhenStoppedAfterTheBlobs() async throws {
    try await ImportHarness.withStores { harness in
      let (_, first) = try await harness.add(NovelFixture())
      let edited = NovelFixture().with { $0.chapters[1].text = "# Static\n\nA new ending." }
      await #expect(throws: ContentWriteError.self) { try await harness.add(edited, through: Stop(at: .blobsStored).importer(harness.stores)) }
      #expect(try await harness.text("chapter-2") == NovelFixture().chapters[1].text)
      #expect(try await harness.book()?.record.revision == first.revision)
      #expect(try await harness.work()?.record.revision == first.revision)

      let (preview, outcome) = try await harness.add(edited)
      #expect(preview.changedCount == 1)
      #expect(try await harness.text("chapter-2") == edited.chapters[1].text)
      #expect(try await harness.work()?.record.revision == outcome.revision)
    }
  }

  @Test func shouldConvergeWhenStoppedAfterTheContentSwap() async throws {
    try await ImportHarness.withStores { harness in
      await #expect(throws: ContentWriteError.self) { try await harness.add(NovelFixture(), through: Stop(at: .contentSwapped).importer(harness.stores)) }
      #expect(try await harness.reads.hasContent(try Fixture.novel()))
      #expect(try await harness.work() == nil)

      let (preview, outcome) = try await harness.add(NovelFixture())
      #expect(!preview.isUpdate)
      #expect((preview.newCount, preview.sameCount) == (0, 2))
      #expect(preview.bytesToStore == FixtureImages.png.count)
      #expect(outcome.stored.isEmpty)
      let work = try #require(try await harness.work())
      #expect(work.record.revision == outcome.revision)

      let content = try await harness.pendingChanges(.content)
      let main = try await harness.pendingChanges(.main)
      try await harness.add(NovelFixture())
      #expect(try await harness.pendingChanges(.content) == content)
      #expect(try await harness.pendingChanges(.main) == main)
    }
  }

  @Test func shouldReportAnUnsettledLibraryEntryAsAChangeWhenNothingElseIs() async throws {
    try await ImportHarness.withStores { harness in
      let coverless = NovelFixture().with { $0.cover = nil }
      await #expect(throws: ContentWriteError.self) { try await harness.add(coverless, through: Stop(at: .contentSwapped).importer(harness.stores)) }
      let preview = try await harness.importer.preview(try coverless.package())
      #expect(preview.bytesToStore == 0)
      #expect(!preview.isSettled)
      #expect(preview.hasChanges)
      try await harness.add(coverless)
      let settled = try await harness.importer.preview(try coverless.package())
      #expect(settled.isSettled)
      #expect(!settled.hasChanges)
    }
  }

  @Test func shouldClearTheCoverThumbnailWhenTheSourceDropsItsCover() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      #expect(try await harness.work()?.record.coverThumb != nil)
      try await harness.add(NovelFixture().with { $0.cover = nil })
      #expect(try await harness.work()?.record.coverThumb == nil)
    }
  }

  @Test func shouldRefuseASecondImportOfTheSameNovelWhileOneRuns() async throws {
    try await ImportHarness.withStores { harness in
      let stores = harness.stores
      let package = try NovelFixture().package()
      let racing = ContentImporter(stores: stores) { stage async throws(ContentWriteError) in
        guard stage == .blobsStored else { return }
        do throws(ContentWriteError) {
          let other = ContentImporter(stores: stores)
          _ = try await other.apply(package, preview: try await other.preview(package))
          throw .previewMismatch
        } catch {
          guard case .importInProgress = error else { throw error }
        }
      }
      _ = try await racing.apply(package, preview: try await racing.preview(package))
      #expect(try await harness.work()?.record.revision == package.revision)
    }
  }

  @Test func shouldNotSettleTheWorkWhenTheContentMovedOnAfterTheSwap() async throws {
    try await ImportHarness.withStores { harness in
      let stores = harness.stores
      let novel = try Fixture.novel()
      let removing = ContentImporter(stores: stores) { stage async throws(ContentWriteError) in
        guard stage == .contentSwapped else { return }
        _ = try await ContentRemoval.removeDownload(of: novel, in: stores)
      }
      await expectFailure("reader_content.preview_outdated") { try await harness.add(NovelFixture(), through: removing) }
      #expect(try await harness.work() == nil)
    }
  }

  @Test func shouldRefuseAPreviewMadeForOtherContentUnderTheSameRevision() async throws {
    try await ImportHarness.withStores { harness in
      let fixed = NovelFixture().with { $0.revision = "fixed" }
      let preview = try await harness.importer.preview(try fixed.package())
      let edited = try fixed.with { $0.chapters[1].text = "# Static\n\nAnother text." }.package()
      await expectFailure("reader_content.preview_mismatch") { _ = try await harness.importer.apply(edited, preview: preview) }
    }
  }

  @Test func shouldRefuseAPreviewForAPackageWithTheSameChecksumsButOtherNumbersOrCaptions() async throws {
    try await ImportHarness.withStores { harness in
      let fixed = NovelFixture().with { $0.revision = "fixed" }
      let preview = try await harness.importer.preview(try fixed.package())
      let renumbered = try fixed.with { $0.chapters[1].number = 3 }.package()
      let renamed = try fixed.with { $0.characters = [("Nia", FixtureImages.jpeg)] }.package()
      #expect(renumbered.chapters.map(\.sha256) == preview.chapters.map(\.digest))
      #expect(renamed.images.map(\.sha256) == preview.images.map(\.digest))
      await expectFailure("reader_content.preview_mismatch") { _ = try await harness.importer.apply(renumbered, preview: preview) }
      await expectFailure("reader_content.preview_mismatch") { _ = try await harness.importer.apply(renamed, preview: preview) }
    }
  }

  @Test func shouldRefuseARemotePackageBeyondTheLimitsAFileMayReach() async throws {
    try await ImportHarness.withStores { harness in
      let novel = try Fixture.novel()
      let text = Data("# One".utf8)
      let chapter = PackageChapter(number: 1, title: "One", sourceID: nil, sha256: .of(text), isVerified: true, words: 2, markdown: text)
      let long = String(repeating: "x", count: 20_001)
      let image = PackageImage(role: .scene, file: "a.png", position: 0, type: .png, sha256: .of(FixtureImages.png), data: FixtureImages.png)
      let longTitle = PackageChapter(number: 1, title: long, sourceID: nil, sha256: .of(text), isVerified: true, words: 2, markdown: text)
      let captioned = PackageImage(role: .scene, file: "a.png", caption: long, position: 0, type: .png, sha256: .of(FixtureImages.png), data: FixtureImages.png)
      let packages = [
        ReadingPackage(novel: novel, revision: "r", title: "T", chapters: []),
        ReadingPackage(novel: novel, revision: "r", title: " ", chapters: [chapter]),
        ReadingPackage(novel: novel, revision: "r", title: long, chapters: [chapter]),
        ReadingPackage(novel: novel, revision: "r", title: "T", author: long, chapters: [chapter]),
        ReadingPackage(novel: novel, revision: "r", title: "T", summary: long + long, chapters: [chapter]),
        ReadingPackage(novel: novel, revision: "r", title: "T", tags: [long], chapters: [chapter]),
        ReadingPackage(novel: novel, revision: "r", title: "T", tags: (0...64).map { "tag \($0)" }, chapters: [chapter]),
        ReadingPackage(novel: novel, revision: "r", title: "T", chapters: [longTitle]),
        ReadingPackage(novel: novel, revision: "r", title: "T", chapters: [chapter], images: [captioned]),
        ReadingPackage(novel: novel, revision: "r", title: "T", chapters: [chapter], images: Array(repeating: image, count: ImportLimits.standard.images + 1)),
      ]
      for package in packages {
        await expectFailure("reader_content.invalid_package") { _ = try await harness.importer.preview(package) }
      }
    }
  }

  @Test func shouldReleaseTheImportGateWhenAnApplyIsCancelled() async throws {
    try await ImportHarness.withStores { harness in
      let package = try NovelFixture().package()
      let (entered, signal) = AsyncStream<Void>.makeStream()
      let waiting = ContentImporter(stores: harness.stores) { stage async throws(ContentWriteError) in
        guard stage == .blobsStored else { return }
        signal.yield()
        do {
          try await Task.sleep(for: .seconds(600))
        } catch {
          throw .store(.aborted(error))
        }
      }
      let preview = try await waiting.preview(package)
      let task = Task { try await waiting.apply(package, preview: preview) }
      for await _ in entered { break }
      task.cancel()
      let result = await task.result
      #expect(throws: ContentWriteError.self) { try result.get() }
      _ = try await harness.importer.apply(package, preview: try await harness.importer.preview(package))
      #expect(try await harness.work()?.record.revision == package.revision)
    }
  }

  @Test func shouldNotReuseABlobWhoseFileWasTampered() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let id = try Fixture.chapter("chapter-1")
      let record = try #require(try await harness.stores.content.read { transaction in try ChapterRecord.read(key: .chapter(novel, id), in: transaction) }.entry)
      let blob = try #require(record.record.blob)
      try Data("tampered".utf8).write(to: try #require(try await harness.stores.blobs(.content).localURL(of: blob)))
      let other = NovelFixture().with {
        $0.id = "tide-and-tin-77aa"
        $0.chapters = [.numbered(1, NovelFixture().chapters[0].text)]
        $0.cover = nil
        $0.characters = []
        $0.scenes = []
      }
      let (_, outcome) = try await harness.add(other)
      #expect(outcome.blobsPut == 1)
      #expect(try await harness.text("chapter-1", of: other) == other.chapters[0].text)
    }
  }

  @Test func shouldRefuseAPreviewTheLibraryHasMovedPast() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let stale = try NovelFixture().with { $0.chapters.append(.numbered(3, "# Three")) }.package()
      let preview = try await harness.importer.preview(stale)
      try await harness.add(NovelFixture().with { $0.chapters.removeLast() })
      await #expect {
        try await harness.importer.apply(stale, preview: preview)
      } throws: { error in
        guard case .previewOutdated = error as? ContentWriteError else { return false }
        return true
      }
      await #expect {
        try await harness.importer.apply(try NovelFixture().package(), preview: preview)
      } throws: { error in
        guard case .previewMismatch = error as? ContentWriteError else { return false }
        return true
      }
    }
  }

  @Test func shouldRetireImagesTheSourceNoLongerShipsAndStopNamingTheirBlobs() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      try await harness.add(NovelFixture().with { $0.characters = [] })
      let novel = try Fixture.novel()
      #expect(try await harness.reads.listing(of: novel).images.map(\.role) == [.known(.cover), .known(.scene)])
      let images = try await harness.stores.content.read { transaction in try BookImageRecord.listing(of: novel, in: transaction).entries }
      let retired = try #require(images.first { $0.record.role == .known(.character) })
      #expect(retired.isRemoved)
      #expect(retired.record.blob == nil)

      let (preview, _) = try await harness.add(NovelFixture())
      #expect(preview.bytesToStore == FixtureImages.jpeg.count)
      #expect(try await harness.reads.listing(of: novel).images.count == 3)
    }
  }

  @Test func shouldReuseTheBlobAnotherNovelHoldsForTheSameBytes() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let other = NovelFixture().with {
        $0.id = "tide-and-tin-77aa"
        $0.chapters = [.numbered(1, NovelFixture().chapters[0].text)]
        $0.characters = []
        $0.scenes = []
      }
      let (preview, outcome) = try await harness.add(other)
      #expect(preview.bytesToStore == FixtureImages.png.count)
      #expect(outcome.blobsPut == 1)
      let chapters = try await harness.stores.content.read { transaction in try ChapterRecord.listing(in: transaction).entries.map(\.record) }
      let blobs = Set(chapters.filter { $0.number == 1 }.compactMap(\.blob))
      #expect(chapters.filter { $0.number == 1 }.count == 2)
      #expect(blobs.count == 1)
    }
  }
}
