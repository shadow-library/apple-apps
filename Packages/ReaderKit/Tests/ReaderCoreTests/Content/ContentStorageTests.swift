import Foundation
import ShadowStore
import ShadowSync
import Testing

@testable import ReaderCore

@Suite("Content storage", TestTimeLimit.standard)
struct ContentStorageTests {
  private typealias Fixture = ReaderStoreFixture

  private static let other = NovelFixture().with {
    $0.id = "tide-and-tin-77aa"
    $0.title = "Tide & Tin"
    $0.chapters = [.numbered(1, NovelFixture().chapters[0].text), .numbered(2, "# Tin\n\nOnly here.")]
    $0.cover = nil
    $0.characters = []
    $0.scenes = []
  }

  private static func otherNovel() throws -> NovelID { try Fixture.novel(other.id) }

  private func file(of blob: BlobID, in harness: ImportHarness) async throws -> URL? {
    try await harness.stores.blobs(.content).localURL(of: blob)
  }

  private func chapterBlob(_ chapter: String, of novel: NovelID, in harness: ImportHarness) async throws -> BlobID {
    let id = try Fixture.chapter(chapter)
    let blob = try await harness.stores.content.read { transaction in try ChapterRecord.read(key: .chapter(novel, id), in: transaction) }.entry?.record.blob
    return try #require(blob)
  }

  private func setFinished(_ novel: NovelID, in harness: ImportHarness) async throws {
    _ = try await harness.stores.main.write { transaction in
      try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.status = .known(.finished) }
    }
  }

  @Test func shouldSumEveryNovelsHeldBytesAndCountASharedFileOnceInTheTotal() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      try await harness.add(Self.other)
      let novel = try Fixture.novel()
      try await setFinished(novel, in: harness)

      let summary = try await StorageReads(stores: harness.stores).summary()

      let salt = try #require(summary.novels.first { $0.novel == novel })
      let tide = try #require(summary.novels.first { $0.novel == (try Self.otherNovel()) })
      #expect(salt.bytes == (try await harness.reads.storageSize(of: novel)))
      #expect(tide.bytes == (try await harness.reads.storageSize(of: try Self.otherNovel())))
      #expect(summary.novels.map(\.novel) == [novel, try Self.otherNovel()])
      #expect(summary.totalBytes == salt.bytes + tide.bytes - Self.other.chapters[0].text.utf8.count)
      #expect(salt.isFinished && !tide.isFinished)
      #expect(summary.finished.map(\.novel) == [novel])
      #expect(summary.finishedBytes == salt.bytes)
      #expect(salt.holding == .complete && salt.place == .library && salt.chapterCount == 2 && salt.title == "Salt & Static")
      #expect(summary.orphans.isEmpty)
    }
  }

  @Test func shouldCountAFileTwoFinishedNovelsShareOnceInWhatTheyHold() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      try await harness.add(Self.other)
      try await setFinished(try Fixture.novel(), in: harness)
      try await setFinished(try Self.otherNovel(), in: harness)

      let summary = try await StorageReads(stores: harness.stores).summary()

      #expect(summary.finished.count == 2)
      #expect(summary.finishedBytes == summary.totalBytes)
      #expect(summary.finishedBytes == summary.finished.map(\.bytes).reduce(0, +) - Self.other.chapters[0].text.utf8.count)
    }
  }

  @Test func shouldSayHowMuchOfANovelIsHeldWhenAFileIsMissing() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let before = try #require(try await StorageReads(stores: harness.stores).summary().novels.first)
      let url = try #require(try await file(of: try await chapterBlob("chapter-2", of: novel, in: harness), in: harness))
      try FileManager.default.removeItem(at: url)

      let after = try #require(try await StorageReads(stores: harness.stores).summary().novels.first)

      #expect(after.holding == .partial)
      #expect(after.bytes == before.bytes - NovelFixture().chapters[1].text.utf8.count)
    }
  }

  @Test func shouldListContentLeftByAWorkRemovedFromTheLibraryAndContentNoWorkNames() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      try await setFinished(novel, in: harness)
      _ = try await harness.stores.main.write { transaction in try WorkRecord.remove(ReaderKey.work(novel).ref, in: &transaction) }
      let stray = try Fixture.novel("stray-novel-01")
      let text = Data("# Stray\n\nNobody's.".utf8)
      let blob = try await harness.stores.blobs(.content).put(text)
      _ = try await harness.stores.content.write { transaction in
        try ChapterRecord(
          novel: stray, chapter: try Fixture.chapter("s1"), number: 1, title: "Stray", sha256: ContentDigest.of(text), words: 2, blob: blob, byteCount: text.count,
          revision: "x"
        ).save(in: &transaction)
      }

      let summary = try await StorageReads(stores: harness.stores).summary()

      let removed = try #require(summary.novels.first { $0.novel == novel })
      let unknown = try #require(summary.novels.first { $0.novel == stray })
      #expect(removed.place == .removedFromLibrary && removed.title == "Salt & Static" && !removed.isFinished)
      #expect(unknown.place == .unknown && unknown.title == stray.text && unknown.bytes == text.count)
      #expect(Set(summary.orphans.map(\.novel)) == [novel, stray])
      #expect(summary.finished.isEmpty)
    }
  }

  @Test func shouldObserveTheSummaryAsDownloadsComeAndGo() async throws {
    try await ImportHarness.withStores { harness in
      var stream = StorageReads(stores: harness.stores).observeSummary().makeAsyncIterator()
      #expect(try await stream.next()?.novels.isEmpty == true)

      try await harness.add(NovelFixture())
      var summary = try #require(try await stream.next())
      while summary.novels.first?.holding != .complete { summary = try #require(try await stream.next()) }
      #expect(summary.onDevice.map(\.novel) == [try Fixture.novel()])

      _ = try await ContentRemoval.removeDownload(of: try Fixture.novel(), in: harness.stores)
      while !summary.novels.isEmpty { summary = try #require(try await stream.next()) }
      #expect(summary.totalBytes == 0)
    }
  }

  @Test func shouldFreeTheFilesARemovedDownloadNoLongerNamesAndKeepSharedOnes() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      try await harness.add(Self.other)
      let novel = try Fixture.novel()
      let shared = try await chapterBlob("chapter-1", of: novel, in: harness)
      let removed = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
      let freedBytes = NovelFixture().chapters[1].text.utf8.count + FixtureImages.png.count + FixtureImages.jpeg.count + FixtureImages.gif.count

      let release = try await ContentRelease.releaseUnused(in: harness.stores, olderThan: .zero)

      #expect(release == .released(downloads: .released(count: 4, bytes: freedBytes), covers: .released(count: 0, bytes: 0)))
      #expect(release.freedBytes == freedBytes)
      #expect(!release.downloadsAwaitSync)
      for blob in removed.released { #expect(try await file(of: blob, in: harness) == nil) }
      #expect(try await file(of: shared, in: harness) != nil)
      #expect(try await harness.text("chapter-1", of: Self.other) == Self.other.chapters[0].text)
      let thumb = try #require(try await harness.work()?.record.coverThumb)
      #expect(try await harness.stores.blobs(.main).localURL(of: thumb) != nil)
      #expect(try await ContentRelease.releaseUnused(in: harness.stores, olderThan: .zero).freedBytes == 0)

      try await harness.add(NovelFixture())
      #expect(try await harness.text("chapter-2") == NovelFixture().chapters[1].text)
    }
  }

  @Test func shouldKeepFilesPutWithinTheMinimumAge() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      _ = try await ContentRemoval.removeDownload(of: try Fixture.novel(), in: harness.stores)

      #expect(try await ContentRelease.releaseUnused(in: harness.stores) == .released(downloads: .released(count: 0, bytes: 0), covers: .released(count: 0, bytes: 0)))
    }
  }

  @Test func shouldPostponeWhileAnImportHasPutBlobsItHasNotNamedYet() async throws {
    try await ImportHarness.withStores { harness in
      let gate = ImportPause()
      let importer = ContentImporter(stores: harness.stores, limits: .standard) { stage async throws(ContentWriteError) in
        if stage == .blobsStored { await gate.hold() }
      }
      let running = Task { try await harness.add(NovelFixture(), through: importer) }
      await gate.reached()

      #expect(try await ContentRelease.releaseUnused(in: harness.stores, olderThan: .zero) == .postponed)

      await gate.open()
      _ = try await running.value
      #expect(try await harness.text("chapter-2") == NovelFixture().chapters[1].text)
      #expect(try await ContentRelease.releaseUnused(in: harness.stores, olderThan: .zero).freedBytes == 0)
    }
  }

  @Test func shouldPostponeWhileAnImportRunsThroughAnotherOpeningOfTheSameLibrary() async throws {
    try await ImportHarness.withStores { harness in
      let link = harness.root.deletingLastPathComponent().appending(path: "link-\(UUID().uuidString)")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: harness.root)
      defer { try? FileManager.default.removeItem(at: link) }
      let other = try ReaderStores.open(in: try ReaderVault(directory: link))
      #expect(ImportGate.Library(other) == ImportGate.Library(harness.stores))
      let gate = ImportPause()
      let importer = ContentImporter(stores: other, limits: .standard) { stage async throws(ContentWriteError) in
        if stage == .blobsStored { await gate.hold() }
      }
      let running = Task { try await harness.add(NovelFixture(), through: importer) }
      await gate.reached()

      #expect(try await ContentRelease.releaseUnused(in: harness.stores, olderThan: .zero) == .postponed)

      await gate.open()
      _ = try await running.value
      #expect(try await harness.text("chapter-2") == NovelFixture().chapters[1].text)
    }
  }

  @Test func shouldHoldAnImportThatStartsDuringARelease() async throws {
    try await ImportHarness.withStores { harness in
      let library = ImportGate.Library(harness.stores)
      let stages = StageLog()
      let importer = ContentImporter(stores: harness.stores, limits: .standard) { stage async throws(ContentWriteError) in await stages.record(stage) }
      #expect(await ImportGate.shared.enterMaintenance(of: library))

      let running = Task { try await harness.add(NovelFixture(), through: importer) }
      for _ in 0..<50 { await Task.yield() }
      try await Task.sleep(for: .milliseconds(50))
      #expect(await stages.seen.isEmpty)

      await ImportGate.shared.leaveMaintenance(of: library)
      _ = try await running.value
      #expect(await stages.seen.contains(.blobsStored))
      #expect(try await harness.text("chapter-2") == NovelFixture().chapters[1].text)
    }
  }

  @Test func shouldStoreTheCoverThumbnailAgainWhenTheOneItsPreviewKeptWasFreedMeanwhile() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let package = try NovelFixture().package()
      let preview = try await harness.importer.preview(package)
      let first = try #require(try await harness.work()?.record.coverThumb)
      let replacement = try await harness.stores.blobs(.main).put(FixtureImages.jpeg)
      _ = try await harness.stores.main.write { transaction in
        try WorkRecord.edit(key: .work(novel), in: &transaction) { $0.coverThumb = replacement }
      }
      let release = try await ContentRelease.releaseUnused(in: harness.stores, olderThan: .zero)
      #expect(release == .released(downloads: .released(count: 0, bytes: 0), covers: .released(count: 1, bytes: FixtureImages.png.count)))
      #expect(try await harness.stores.blobs(.main).localURL(of: first) == nil)

      _ = try await harness.importer.apply(package, preview: preview)

      let thumb = try #require(try await harness.work()?.record.coverThumb)
      let file = try #require(try await harness.stores.blobs(.main).localURL(of: thumb))
      #expect(try Data(contentsOf: file) == FixtureImages.png)
    }
  }
}

private actor StageLog {
  private(set) var seen = [ImportStage]()

  func record(_ stage: ImportStage) {
    seen.append(stage)
  }
}

private actor ImportPause {
  private var held: CheckedContinuation<Void, Never>?
  private var arrival: CheckedContinuation<Void, Never>?
  private var hasArrived = false

  func hold() async {
    hasArrived = true
    arrival?.resume()
    arrival = nil
    await withCheckedContinuation { held = $0 }
  }

  func reached() async {
    guard !hasArrived else { return }
    await withCheckedContinuation { arrival = $0 }
  }

  func open() {
    held?.resume()
    held = nil
  }
}
