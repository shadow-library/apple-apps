import Foundation
import ShadowStore
import ShadowSync
import Testing

@testable import ReaderCore

@Suite("UpdateEngine safety", TestTimeLimit.standard)
struct UpdateSafetyTests {
  private typealias Fixture = ReaderStoreFixture

  enum LimitCase: String, CaseIterable, Sendable {
    case chapters
    case chapterBytes
    case images
    case imageBytes
    case totalBytes

    var limits: ImportLimits {
      switch self {
      case .chapters: ImportLimits(entries: 2)
      case .chapterBytes: ImportLimits(chapterBytes: 10)
      case .images: ImportLimits(images: 0)
      case .imageBytes: ImportLimits(imageBytes: 4)
      case .totalBytes: ImportLimits(totalBytes: 10)
      }
    }

    func matches(_ limit: UpdateLimit?) -> Bool {
      switch (self, limit) {
      case (.chapters, .chapters?), (.chapterBytes, .chapterBytes?), (.images, .images?), (.imageBytes, .imageBytes?), (.totalBytes, .totalBytes?): true
      default: false
      }
    }
  }

  private static let first = SiteNovel()
  private static let third = FixtureChapter.numbered(3, "# Low Water\n\nThe harbour emptied overnight.")
  private static let second = first.with {
    $0.revision = "rev-2"
    $0.chapters.append(third)
  }

  @Test func shouldOfferNothingOnceANewerRevisionArrivesBetweenChecks() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.second])
      let engine = harness.engine()
      #expect(try await engine.check().available.map(\.revision) == ["rev-2"])

      let synced = Self.second.with {
        $0.revision = "rev-3"
        $0.chapters[0].text = "# The Salt Road\n\nThe lamp went out."
      }
      try harness.site.publish([synced])
      try await harness.importDirectly(synced)
      #expect(try await engine.available().isEmpty)
      #expect(try await engine.list().items.map(\.state) == [.notChecked])

      let manifests = harness.site.requests(to: Self.first.manifestPath)
      let report = try await engine.check()
      #expect(report.available.isEmpty)
      #expect(report.failures.isEmpty)
      #expect(harness.site.requests(to: Self.first.manifestPath) == manifests)
      #expect(try await harness.book(Self.first)?.revision == "rev-3")
      #expect(try await engine.list().items.map(\.state) == [.upToDate])
    }
  }

  @Test func shouldDropAnOlderPlanOnceTheRevisionItMissedArrives() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.second])
      let engine = harness.engine()
      #expect(try await engine.check().available.map(\.revision) == ["rev-2"])

      let newest = Self.second.with { $0.revision = "rev-3" }
      try harness.site.publish([newest])
      harness.site.fail(Self.first.manifestPath)
      #expect(try await engine.check().failures.map(\.error.code) == ["catalog.unavailable"])
      try await harness.importDirectly(newest)

      #expect(try await engine.available().isEmpty)
      #expect(try await engine.list().items.map(\.state) == [.notChecked])
      #expect(try await harness.book(Self.first)?.revision == "rev-3")
    }
  }

  @Test func shouldNeverOfferToReplaceARevisionTheCatalogNeverNamed() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.second])
      let engine = harness.engine()
      _ = try await engine.check()

      try await harness.importDirectly(Self.second.with { $0.revision = "local-9" })
      let report = try await engine.check()
      #expect(report.available.isEmpty)
      #expect(report.failures.isEmpty)
      #expect(try await engine.available().isEmpty)
      #expect(try await engine.list().items.map(\.state) == [.localRevision])

      let replacing = try await engine.update(for: try Fixture.novel(Self.first.id))
      #expect(replacing.replacesLocalRevision)
      #expect(replacing.storedRevision == "local-9")
      #expect(try await harness.book(Self.first)?.revision == "local-9")
    }
  }

  @Test func shouldReadTheContentStoreOnceForEveryNovelACheckPlans() async throws {
    try await UpdateHarness.run { harness in
      let novels = (0..<4).map { index in SiteNovel(id: "novel-\(index)-aa", title: "Novel \(index)") }
      try harness.site.publish(novels)
      for novel in novels { try await harness.followAndDownload(novel) }
      let engine = harness.engine()

      _ = try await engine.check()
      #expect(await engine.contentScans == 0)

      try harness.site.publish(novels.map { novel in novel.with { $0.revision = "rev-2" }.with { $0.chapters.append(Self.third) } })
      #expect(try await engine.check().available.count == 4)
      #expect(await engine.contentScans == 1)
      #expect(try await engine.available().count == 4)
      #expect(await engine.contentScans == 2)
      _ = try await engine.check()
      #expect(await engine.contentScans == 3)
    }
  }

  @Test(arguments: LimitCase.allCases)
  func shouldRefuseAnUpdateBeyondALibraryLimitBeforeDownloadingIt(_ limit: LimitCase) async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let scene = SiteImage(role: "scene", chapter: "chapter-2", data: SiteImage.png(3))
      let next = Self.second.with { $0.images = [scene] }
      try harness.site.publish([next])
      let engine = harness.engine(limits: limit.limits)

      let report = try await engine.check()
      #expect(report.available.isEmpty)
      #expect(report.failures.map(\.error.code) == ["reader_update.exceeds_limit"])
      #expect(try await engine.sourceStatuses().first?.checkedThrough == harness.site.newestChange)
      #expect(try await engine.workStatuses().first?.failureCode == "reader_update.exceeds_limit")
      let list = try await engine.list()
      guard case .tooLarge(_, let exceeded) = list.items.first?.state else {
        Issue.record("expected the update to be listed as too large")
        return
      }
      #expect(limit.matches(exceeded))

      let update = try await engine.update(for: try Fixture.novel(Self.first.id))
      #expect(limit.matches(update.limitExceeded))
      do throws(UpdateError) {
        try await engine.apply(update)
        Issue.record("expected the limit to stop the update")
      } catch {
        guard case .exceedsLimit(let exceeded) = error else { throw error }
        #expect(limit.matches(exceeded))
      }
      _ = try await engine.check()
      #expect(harness.site.requests(to: next.chapterPath(Self.third)) == 0)
      let imageRequests = harness.site.server.requests.compactMap(\.url).filter { $0.path().contains("/images/") }
      #expect(imageRequests.isEmpty)
      #expect(try await harness.book(Self.first)?.revision == "rev-1")
    }
  }

  @Test func shouldFetchTheCoverAgainWhenTheStoredOneCannotBeRead() async throws {
    try await UpdateHarness.run { harness in
      let cover = SiteImage(role: "cover", chapter: nil, data: SiteImage.png(9))
      let novel = Self.first.with { $0.images = [cover] }
      try harness.site.publish([novel])
      try await harness.followAndDownload(novel)
      let stored = try #require(try await harness.listing(novel).images.first)
      let blob = try #require(stored.blob)
      let url = try #require(try await harness.stores.blobs(.content).localURL(of: blob))
      try Data("damaged".utf8).write(to: url)

      try harness.site.publish([novel.with { $0.revision = "rev-2" }.with { $0.chapters.append(Self.third) }])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)
      let outcome = try await engine.apply(update)
      #expect(outcome.skippedImages == 0)
      let image = try #require(try await harness.listing(novel).images.first)
      #expect(image.role == .known(.cover))
      #expect(try await harness.reads.data(of: image) == cover.data)
      #expect(try await harness.work(novel)?.coverThumb != nil)
      let path = try #require(try harness.site.manifest(novel).images.first?.path.text)
      #expect(harness.site.requests(to: path) == 2)
    }
  }

  @Test func shouldRefuseToImportOverContentThatChangedAfterTheDownload() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.second])
      let elsewhere = Self.first.with {
        $0.revision = "rev-3"
        $0.title = "Salt and Static"
      }
      let engine = harness.engine { stage async throws(UpdateError) in
        guard stage == .downloaded else { return }
        do {
          try await harness.importDirectly(elsewhere)
        } catch {
          Issue.record("the import meanwhile failed: \(error)")
        }
      }
      let update = try #require(try await engine.check().available.first)
      do throws(UpdateError) {
        try await engine.apply(update)
        Issue.record("expected the stale plan to be refused")
      } catch {
        #expect(error.code == "reader_content.preview_outdated")
      }
      #expect(try await harness.book(Self.first)?.revision == "rev-3")
      #expect(try await harness.book(Self.first)?.title == "Salt and Static")
      #expect(try await harness.listing(Self.first).chapters.count == 2)
    }
  }

  @Test func shouldRefuseAnUpdateWhileAnotherImportOfTheNovelRuns() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.second])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)

      let gate = StageGate()
      let (reached, signal) = AsyncStream<Void>.makeStream()
      let importer = ContentImporter(stores: harness.stores) { stage async throws(ContentWriteError) in
        guard stage == .blobsStored else { return }
        signal.yield()
        await gate.wait()
      }
      let manual = Task { try await harness.importDirectly(Self.first.with { $0.revision = "manual" }, through: importer) }
      for await _ in reached { break }
      do throws(UpdateError) {
        try await engine.apply(update)
        Issue.record("expected the running import to refuse the update")
      } catch {
        #expect(error.code == "reader_content.import_in_progress")
      }
      await gate.open()
      _ = try await manual.value
      #expect(try await harness.book(Self.first)?.revision == "manual")
    }
  }

  @Test func shouldFlagANovelTheCatalogDroppedWithoutHoldingBackTheCheck() async throws {
    try await UpdateHarness.run { harness in
      let other = SiteNovel(id: "lantern-keeper-77aa", title: "Lantern Keeper")
      try harness.site.publish([Self.first, other])
      try await harness.followAndDownload(Self.first)
      try await harness.followAndDownload(other)
      try harness.site.publish([other.with { $0.revision = "rev-2" }])
      harness.site.fail(Self.first.manifestPath, status: 404)
      let engine = harness.engine()

      let report = try await engine.check()
      #expect(report.available.map(\.novel.text) == [other.id])
      #expect(report.failures.map(\.error.code) == ["reader_update.not_in_catalog"])
      #expect(try await engine.sourceStatuses().first?.checkedThrough == harness.site.newestChange)
      #expect(try await engine.workStatuses().first { $0.novel.text == Self.first.id }?.isNotInCatalog == true)
      #expect(try await engine.list().items.first { $0.novel.text == Self.first.id }?.state == .notInCatalog)
    }
  }

  @Test func shouldStopOfferingAnImageThatIsNotOne() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let broken = SiteImage(role: "scene", chapter: "chapter-1", data: FixtureImages.text)
      try harness.site.publish([Self.first.with { $0.revision = "rev-2" }.with { $0.images = [broken] }])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)
      #expect(update.missingImages == 1)

      let outcome = try await engine.apply(update)
      #expect(outcome.skippedImages == 1)
      #expect(try await harness.listing(Self.first).images.isEmpty)
      let again = try await engine.update(for: try Fixture.novel(Self.first.id))
      #expect(again.missingImages == 0)
      #expect(!again.hasChanges)
      #expect(try await engine.available().isEmpty)
    }
  }

  @Test func shouldLeaveNoWorkBehindWhenAFirstDownloadFails() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      harness.site.fail(Self.first.chapterPath(Self.first.chapters[0]))
      let engine = harness.engine()
      let novel = try Fixture.novel(Self.first.id)
      let download = try await engine.update(for: novel, from: harness.source)
      #expect(download.isFirstDownload)
      do throws(UpdateError) {
        try await engine.apply(download)
        Issue.record("expected the download to fail")
      } catch {
        #expect(error.code == "catalog.unavailable")
      }
      #expect(try await harness.work(Self.first) == nil)
      #expect(try await harness.book(Self.first) == nil)
    }
  }
}
