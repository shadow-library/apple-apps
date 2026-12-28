import Foundation
import ShadowReading
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("UpdateEngine", TestTimeLimit.standard)
struct UpdateEngineTests {
  private typealias Fixture = ReaderStoreFixture

  private static let first = SiteNovel()
  private static let third = FixtureChapter.numbered(3, "# Low Water\n\nThe harbour emptied overnight.")

  private func expectFailure(_ code: String, _ body: () async throws -> Void) async {
    do {
      try await body()
      Issue.record("expected \(code)")
    } catch {
      #expect((error as? UpdateError)?.code == code)
    }
  }

  @Test func shouldDownloadAFollowedNovelChapterByChapterAsAFirstDownload() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      let outcome = try await harness.followAndDownload(Self.first)
      #expect(outcome.imported?.isUpdate == true)
      #expect(outcome.requestedFiles == 2)
      #expect(try await harness.book(Self.first)?.revision == "rev-1")
      #expect(try await harness.text("chapter-2", of: Self.first) == Self.first.chapters[1].text)
      let work = try #require(try await harness.work(Self.first))
      #expect(work.followed)
      #expect(work.source?.source == harness.source)
      #expect(work.revision == "rev-1")
      #expect(work.chapterCount == 2)
    }
  }

  @Test func shouldFetchOnlyTheNewChapterAndLeaveTheOthersUntouched() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let before = try await harness.listing(Self.first).chapters.map(\.record)
      let second = Self.first.with {
        $0.revision = "rev-2"
        $0.chapters.append(Self.third)
      }
      try harness.site.publish([second])
      let engine = harness.engine()

      let report = try await engine.check()
      #expect(report.failures.isEmpty)
      let update = try #require(report.available.first)
      #expect(report.available.count == 1)
      #expect(update.newChapters.map(\.id) == [try Fixture.chapter("chapter-3")])
      #expect(update.revisedChapters.isEmpty && update.removedChapters.isEmpty)
      #expect(update.unchangedCount == 2)
      #expect(update.bytesToDownload == Data(Self.third.text.utf8).count)
      #expect(update.bundle == nil)
      #expect(!update.isFirstDownload)

      let outcome = try await engine.apply(update)
      #expect(outcome.imported?.stored == [try Fixture.chapter("chapter-3")])
      #expect(outcome.requestedFiles == 1)
      #expect(harness.site.requests(to: second.chapterPath(second.chapters[0])) == 1)
      #expect(harness.site.requests(to: second.chapterPath(Self.third)) == 1)
      let after = try await harness.listing(Self.first).chapters.map(\.record)
      #expect(Array(after.prefix(2)) == before)
      #expect(try await harness.text("chapter-3", of: Self.first) == Self.third.text)
      #expect(try await harness.book(Self.first)?.revision == "rev-2")
      #expect(try await harness.work(Self.first)?.chapterCount == 3)
      #expect(try await engine.available().isEmpty)
      #expect(try await engine.workStatuses().first?.updatedFromSourceAt == UpdateHarness.now)
    }
  }

  @Test func shouldFetchAWikiOnceAndDropItWithTheNovelsNextRevision() async throws {
    try await UpdateHarness.run { harness in
      let wiki = #"{"format":1,"entries":[{"id":"tide","kind":"concept","name":"The tide","about":[{"from":1,"is":"\#(String(repeating: "It takes. ", count: 40_000))"}]}]}"#
      let novel = Self.first.with {
        $0.wiki = wiki
        $0.offersBundle = true
      }
      try harness.site.publish([novel])
      #expect(try await harness.followAndDownload(novel).requestedFiles == 3)
      #expect(try await harness.book(novel)?.wiki == wiki)

      let engine = harness.engine()
      let longer = novel.with {
        $0.revision = "rev-2"
        $0.chapters.append(Self.third)
      }
      try harness.site.publish([longer])
      #expect(try await engine.apply(try #require(try await engine.check().available.first)).requestedFiles == 1)
      #expect(try await harness.book(novel)?.wiki == wiki)

      try harness.site.publish([
        longer.with {
          $0.revision = "rev-3"
          $0.wiki = nil
        }
      ])
      #expect(try await engine.apply(try #require(try await engine.check().available.first)).requestedFiles == 0)
      #expect(try await harness.book(novel)?.wiki == nil)
    }
  }

  @Test func shouldKeepARevisedChapterIdentityAndReportHowPlacesMove() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let novel = try Fixture.novel(Self.first.id)
      let chapter = try Fixture.chapter("chapter-1")
      let document = try MarkdownParser().chapter(Self.first.chapters[0].text)
      let anchor = ReadingAnchor(chapter: chapter, paragraphIndex: 2, in: document)
      let progress = ReadingProgressRecord(
        novel: novel, device: Fixture.device, position: anchor.position, furthest: FurthestPosition(chapter: chapter, fraction: anchor.fraction),
        updatedAtMillis: 1, deviceName: "iPad")
      _ = try await harness.stores.main.write { transaction in try progress.create(in: &transaction) }

      let revisedText = "# The Salt Road\n\nA gull cried.\n\nThe lamp flickered twice.\n\nThe tide came in."
      let second = Self.first.with {
        $0.revision = "rev-2"
        $0.chapters[0].text = revisedText
      }
      try harness.site.publish([second])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)
      #expect(update.revisedChapters.map(\.id) == [chapter])
      #expect(update.newChapters.isEmpty)

      let outcome = try await engine.apply(update)
      #expect(outcome.anchors == AnchorReport(moved: 1))
      #expect(try await harness.text("chapter-1", of: Self.first) == revisedText)
      #expect(try await harness.listing(Self.first).chapters.map(\.record.chapter) == [chapter, try Fixture.chapter("chapter-2")])
      let stored = try await harness.stores.main.read { transaction in try ReadingProgressRecord.read(key: progress.key, in: transaction) }.entry?.record
      #expect(stored == progress)
    }
  }

  @Test func shouldFlagAChapterTheCatalogDroppedAndKeepItReadable() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let second = Self.first.with {
        $0.revision = "rev-2"
        $0.chapters.removeLast()
      }
      try harness.site.publish([second])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)
      #expect(update.removedChapters.map(\.id) == [try Fixture.chapter("chapter-2")])
      #expect(update.bytesToDownload == 0)

      let outcome = try await engine.apply(update)
      #expect(outcome.imported?.noLongerInSource == [try Fixture.chapter("chapter-2")])
      #expect(outcome.requestedFiles == 0)
      #expect(try await harness.listing(Self.first).chapters.map(\.isInSource) == [true, false])
      #expect(try await harness.text("chapter-2", of: Self.first) == Self.first.chapters[1].text)
      #expect(try await engine.available().isEmpty)
    }
  }

  @Test func shouldRecordAMetadataOnlyRevisionWithoutDownloadingAChapter() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let second = Self.first.with {
        $0.revision = "rev-2"
        $0.title = "Salt and Static"
        $0.tags = ["sci-fi", "sea"]
      }
      try harness.site.publish([second])
      let engine = harness.engine()
      let requestsBefore = harness.site.server.requests.count
      let update = try #require(try await engine.check().available.first)
      #expect(update.revisionChanged)
      #expect(update.metadataChanges == [.title, .tags])
      #expect(update.newChapters.isEmpty && update.revisedChapters.isEmpty && update.removedChapters.isEmpty)
      #expect(update.bytesToDownload == 0)

      try await engine.apply(update)
      let chapterRequests = harness.site.server.requests.dropFirst(requestsBefore).filter { $0.url?.path().contains("/chapters/") == true }
      #expect(chapterRequests.isEmpty)
      let work = try #require(try await harness.work(Self.first))
      #expect(work.title == "Salt and Static")
      #expect(work.tags == ["sci-fi", "sea"])
      #expect(work.revision == "rev-2")
      #expect(try await harness.book(Self.first)?.revision == "rev-2")
    }
  }

  @Test func shouldDownloadAnAddedImageOnly() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let scene = SiteImage(role: "scene", chapter: "chapter-2", data: SiteImage.png(7))
      let second = Self.first.with {
        $0.revision = "rev-2"
        $0.images = [scene]
      }
      try harness.site.publish([second])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)
      #expect(update.missingImages == 1)
      #expect(update.bytesToDownload == scene.data.count)

      let outcome = try await engine.apply(update)
      #expect(outcome.requestedFiles == 1)
      let image = try #require(try await harness.listing(Self.first).images.first)
      #expect(image.role == .known(.scene))
      #expect(image.chapter == (try Fixture.chapter("chapter-2")))
      #expect(try await harness.reads.data(of: image) == scene.data)
    }
  }

  @Test func shouldIsolateAFailedManifestAndAdvanceCheckedThroughOnlyOnceEveryFetchSucceeds() async throws {
    try await UpdateHarness.run { harness in
      let other = SiteNovel(id: "lantern-keeper-77aa", title: "Lantern Keeper")
      try harness.site.publish([Self.first, other])
      try await harness.followAndDownload(Self.first)
      try await harness.followAndDownload(other)
      let engine = harness.engine()
      _ = try await engine.check()
      let settled = try #require(try await engine.sourceStatuses().first?.checkedThrough)
      #expect(settled == harness.site.newestChange)

      let firstNext = Self.first.with {
        $0.revision = "rev-2"
        $0.chapters.append(Self.third)
      }
      let otherNext = other.with {
        $0.revision = "rev-2"
        $0.chapters.append(Self.third)
      }
      try harness.site.publish([firstNext, otherNext])
      harness.site.fail(other.manifestPath)

      let failed = try await engine.check()
      #expect(failed.available.map(\.novel) == [try Fixture.novel(Self.first.id)])
      #expect(failed.failures.map(\.novel) == [try Fixture.novel(other.id)])
      #expect(failed.failures.first?.error.code == "catalog.unavailable")
      #expect(try await engine.sourceStatuses().first?.checkedThrough == settled)
      #expect(try await engine.workStatuses().first { $0.novel.text == other.id }?.failureCode == "catalog.unavailable")

      try harness.site.publish([firstNext, otherNext])
      let recovered = try await engine.check()
      #expect(recovered.failures.isEmpty)
      #expect(Set(recovered.available.map(\.novel.text)) == [Self.first.id, other.id])
      #expect(try await engine.sourceStatuses().first?.checkedThrough == harness.site.newestChange)
      #expect(try await engine.workStatuses().allSatisfy { $0.failureCode == nil })
    }
  }

  @Test func shouldReportAnUpdateAsFreshOnlyOnce() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.first.with { $0.revision = "rev-2" }])
      let engine = harness.engine()
      #expect(try await engine.check().fresh.count == 1)
      let again = try await engine.check()
      #expect(again.available.count == 1)
      #expect(again.fresh.isEmpty)
    }
  }

  @Test(arguments: [UpdateStage.downloaded, .blobsStored, .contentSwapped, .workSettled])
  func shouldConvergeWhenAnUpdateStopsAtAnyStage(_ stage: UpdateStage) async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let revised = "# Static\n\nThe radio sang at dawn."
      let second = Self.first.with {
        $0.revision = "rev-2"
        $0.chapters[1].text = revised
        $0.chapters.append(Self.third)
      }
      try harness.site.publish([second])
      let stopping = harness.engine { reached async throws(UpdateError) in
        if reached == stage { throw .downloadUnreadable }
      }
      let update = try #require(try await stopping.check().available.first)
      await expectFailure("reader_update.download_unreadable") { try await stopping.apply(update) }
      switch stage {
      case .downloaded, .blobsStored:
        #expect(try await harness.book(Self.first)?.revision == "rev-1")
        #expect(try await harness.text("chapter-2", of: Self.first) == Self.first.chapters[1].text)
      case .contentSwapped:
        #expect(try await harness.book(Self.first)?.revision == "rev-2")
        #expect(try await harness.work(Self.first)?.revision == "rev-1")
        #expect(try await harness.engine().available().map(\.needsSettling) == [true])
      case .workSettled:
        #expect(try await harness.work(Self.first)?.revision == "rev-2")
      }

      let engine = harness.engine()
      for pending in try await engine.available() { try await engine.apply(pending) }
      #expect(try await harness.book(Self.first)?.revision == "rev-2")
      #expect(try await harness.work(Self.first)?.revision == "rev-2")
      #expect(try await harness.work(Self.first)?.chapterCount == 3)
      #expect(try await harness.text("chapter-2", of: Self.first) == revised)
      #expect(try await harness.text("chapter-3", of: Self.first) == Self.third.text)
      #expect(harness.site.requests(to: second.chapterPath(second.chapters[1])) == 1)
      #expect(harness.site.requests(to: second.chapterPath(Self.third)) == 1)
      #expect(try await engine.available().isEmpty)
    }
  }

  @Test func shouldChangeNothingWhenTheSameUpdateIsAppliedAgain() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.first.with { $0.chapters.append(Self.third) }.with { $0.revision = "rev-2" }])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)
      try await engine.apply(update)
      let changes = try await harness.pendingChanges()
      let requests = harness.site.server.requests.count

      let again = try await engine.apply(update)
      #expect(again.imported == nil)
      #expect(again.requestedFiles == 0)
      #expect(try await harness.pendingChanges() == changes)
      #expect(harness.site.server.requests.count == requests)
    }
  }

  @Test func shouldOfferTheBundleOnlyForAFirstDownload() async throws {
    try await UpdateHarness.run { harness in
      let novel = Self.first.with { $0.offersBundle = true }
      try harness.site.publish([novel])
      let engine = harness.engine()
      try await engine.follow(try harness.site.entry(novel), from: harness.source)
      let download = try await engine.update(for: try Fixture.novel(novel.id))
      #expect(download.isFirstDownload)
      #expect(download.bundle != nil)

      let outcome = try await engine.apply(download)
      #expect(outcome.usedBundle)
      #expect(harness.site.requests(to: novel.chapterPath(novel.chapters[0])) == 0)
      #expect(try await harness.text("chapter-1", of: novel) == novel.chapters[0].text)

      try harness.site.publish([novel.with { $0.revision = "rev-2" }.with { $0.chapters.append(Self.third) }])
      let update = try #require(try await engine.check().available.first)
      #expect(update.bundle == nil)
      #expect(!update.isFirstDownload)
      let applied = try await engine.apply(update)
      #expect(!applied.usedBundle)
      #expect(applied.requestedFiles == 1)
    }
  }

  @Test func shouldRefuseAnUpdateTheDiskCannotHold() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let second = Self.first.with {
        $0.revision = "rev-2"
        $0.chapters.append(Self.third)
      }
      try harness.site.publish([second])
      let engine = harness.engine(space: FixedSpace(bytes: 10))
      let update = try #require(try await engine.check().available.first)
      do throws(UpdateError) {
        try await engine.apply(update)
        Issue.record("expected out of space")
      } catch {
        guard case .outOfSpace(let needed, let available) = error else { throw error }
        #expect(needed == update.bytesToDownload * 2)
        #expect(available == 10)
      }
      #expect(harness.site.requests(to: second.chapterPath(Self.third)) == 0)
      #expect(try await harness.book(Self.first)?.revision == "rev-1")
      #expect(try await engine.workStatuses().first?.failureCode == "reader_update.out_of_space")
    }
  }

  @Test func shouldStopBeforeTheImportWhenCancelledAndLeaveTheOldRevision() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.first.with { $0.revision = "rev-2" }.with { $0.chapters.append(Self.third) }])
      let (engine, gate, reached) = Self.held(harness, at: .downloaded)
      let update = try #require(try await engine.check().available.first)
      let task = Task { try await engine.apply(update) }
      for await _ in reached { break }
      await expectFailure("reader_update.already_running") { try await engine.apply(update) }
      task.cancel()
      await gate.open()
      let result = await task.result
      #expect((try? result.get()) == nil)
      #expect(try await harness.book(Self.first)?.revision == "rev-1")
      #expect(try await engine.workStatuses().first?.failureCode == nil)
    }
  }

  @Test func shouldFinishTheContentSwapOnceTheImportHasBegun() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.first.with { $0.revision = "rev-2" }.with { $0.chapters.append(Self.third) }])
      let (engine, gate, reached) = Self.held(harness, at: .blobsStored)
      let update = try #require(try await engine.check().available.first)
      let task = Task { try await engine.apply(update) }
      for await _ in reached { break }
      task.cancel()
      await gate.open()
      let outcome = try await task.value
      #expect(outcome.revision == "rev-2")
      #expect(outcome.imported?.stored == [try Fixture.chapter("chapter-3")])
      let status = try #require(try await engine.workStatuses().first)
      #expect(status.updatedFromSourceAt == UpdateHarness.now)
      #expect(status.failureCode == nil)
      #expect(harness.folders(of: harness.source).isEmpty)
      #expect(try await harness.book(Self.first)?.revision == "rev-2")
      #expect(try await harness.work(Self.first)?.revision == "rev-2")
      #expect(try await harness.text("chapter-3", of: Self.first) == Self.third.text)
    }
  }

  @Test func shouldNotCheckASourceWithNoFollowedNovelOnThisDevice() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      let engine = harness.engine()
      try await engine.follow(try harness.site.entry(Self.first), from: harness.source)
      let report = try await engine.check()
      #expect(report.checkedSources.isEmpty)
      #expect(harness.site.server.requests.isEmpty)
      #expect(try await harness.work(Self.first)?.followed == true)
    }
  }

  private static func held(_ harness: UpdateHarness, at stage: UpdateStage) -> (UpdateEngine, StageGate, AsyncStream<Void>) {
    let gate = StageGate()
    let (reached, signal) = AsyncStream<Void>.makeStream()
    let engine = harness.engine { current async throws(UpdateError) in
      guard current == stage else { return }
      signal.yield()
      await gate.wait()
    }
    return (engine, gate, reached)
  }
}
