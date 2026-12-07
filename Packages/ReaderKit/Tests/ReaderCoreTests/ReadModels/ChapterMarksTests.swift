import Foundation
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("Chapter marks", TestTimeLimit.standard)
struct ChapterMarksTests {
  private typealias Fixture = ReaderStoreFixture

  private static func chapter(_ id: String, number: Int, revision: String? = "r1", inSource: Bool = true) throws -> ContentChapter {
    ContentChapter(
      record: ChapterRecord(
        novel: try Fixture.novel(), chapter: try Fixture.chapter(id), number: number, title: "Chapter \(number)", sha256: try Fixture.hash("a"), words: 100 * number,
        blob: nil, byteCount: 1_000 * number, revision: revision),
      isInSource: inSource)
  }

  private static func listing(order: [String], chapters: [ContentChapter], revision: String = "r1") throws -> ContentListing {
    ContentListing(
      book: BookRecord(novel: try Fixture.novel(), title: "Salt & Static", revision: revision, chapters: try order.map(Fixture.chapter)), chapters: chapters,
      images: [])
  }

  private static func progress(current: String, furthest: String, fraction millionths: Int, order: [String]) throws -> MergedProgress? {
    let record = ReadingProgressRecord(
      novel: try Fixture.novel(), device: Fixture.device,
      position: ReadingPosition(chapter: try Fixture.chapter(current), fraction: try Fixture.fraction(500_000), paragraphIndex: 0),
      furthest: FurthestPosition(chapter: try Fixture.chapter(furthest), fraction: try Fixture.fraction(millionths)), updatedAtMillis: 1, deviceName: "Test")
    return MergedProgress.merge(rows: [record], chapterOrder: try order.map(Fixture.chapter))
  }

  private static let three = ["c1", "c2", "c3"]

  @Test func shouldMarkChaptersBeforeTheFurthestPlaceReadAndTheCurrentOneCurrent() throws {
    let listing = try Self.listing(order: Self.three, chapters: [try Self.chapter("c1", number: 1), try Self.chapter("c2", number: 2), try Self.chapter("c3", number: 3)])
    let marks = ChapterMarks.marks(for: listing, progress: try Self.progress(current: "c2", furthest: "c2", fraction: 500_000, order: Self.three))
    #expect(marks.map(\.state) == [.read, .current, .unread])
    #expect(marks.map(\.bytes) == [1_000, 2_000, 3_000])
    #expect(marks.map(\.words) == [100, 200, 300])
  }

  @Test func shouldCountTheFurthestChapterReadOnlyOnceItsEndIsReached() throws {
    let listing = try Self.listing(order: Self.three, chapters: [try Self.chapter("c1", number: 1), try Self.chapter("c2", number: 2), try Self.chapter("c3", number: 3)])
    let reached = ChapterMarks.marks(for: listing, progress: try Self.progress(current: "c1", furthest: "c3", fraction: 980_000, order: Self.three))
    #expect(reached.map(\.state) == [.current, .read, .read])
    let short = ChapterMarks.marks(for: listing, progress: try Self.progress(current: "c1", furthest: "c3", fraction: 979_999, order: Self.three))
    #expect(short.map(\.state) == [.current, .read, .unread])
  }

  @Test func shouldPlaceChaptersByTheBooksOrderRatherThanTheListingsNumbers() throws {
    let order = ["c1", "c3", "c2"]
    let listing = try Self.listing(order: order, chapters: [try Self.chapter("c1", number: 1), try Self.chapter("c2", number: 2), try Self.chapter("c3", number: 3)])
    let marks = ChapterMarks.marks(for: listing, progress: try Self.progress(current: "c1", furthest: "c3", fraction: 400_000, order: order))
    #expect(marks.map(\.id) == [try Fixture.chapter("c1"), try Fixture.chapter("c2"), try Fixture.chapter("c3")])
    #expect(marks.map(\.state) == [.current, .unread, .unread])
  }

  @Test func shouldPlaceAChapterNoLongerInTheSourceByItsNumber() throws {
    let listing = try Self.listing(
      order: ["c1", "c3"], chapters: [try Self.chapter("c1", number: 1), try Self.chapter("c2", number: 2, inSource: false), try Self.chapter("c3", number: 3)])
    let marks = ChapterMarks.marks(for: listing, progress: try Self.progress(current: "c3", furthest: "c3", fraction: 990_000, order: ["c1", "c3"]))
    #expect(marks.map(\.state) == [.read, .read, .current])
    #expect(marks.map(\.change) == [nil, .noLongerInSource, nil])
  }

  @Test func shouldMarkNothingReadWhenTheFurthestChapterIsNotStoredHere() throws {
    let listing = try Self.listing(order: ["c1", "c2"], chapters: [try Self.chapter("c1", number: 1), try Self.chapter("c2", number: 2)])
    let marks = ChapterMarks.marks(for: listing, progress: try Self.progress(current: "c9", furthest: "c9", fraction: 990_000, order: ["c1", "c2", "c9"]))
    #expect(marks.map(\.state) == [.unread, .unread])
  }

  @Test func shouldLeaveEveryChapterUnreadAndUnchangedBeforeAnyReadingOfAFirstImport() throws {
    let listing = try Self.listing(order: Self.three, chapters: [try Self.chapter("c1", number: 1), try Self.chapter("c2", number: 2), try Self.chapter("c3", number: 3)])
    let marks = ChapterMarks.marks(for: listing, progress: nil)
    #expect(marks.map(\.state) == [.unread, .unread, .unread])
    #expect(marks.allSatisfy { $0.change == nil })
  }

  @Test func shouldMarkUpdatedWhenAChapterKeptFromAnEarlierRevisionIsNoLongerInTheSource() throws {
    let listing = try Self.listing(
      order: ["c1", "c2"],
      chapters: [
        try Self.chapter("c1", number: 1, revision: "r2"), try Self.chapter("c2", number: 2, revision: "r2"),
        try Self.chapter("c3", number: 3, revision: "r1", inSource: false),
      ], revision: "r2")
    #expect(ChapterMarks.marks(for: listing, progress: nil).map(\.change) == [.updated, .updated, .noLongerInSource])
  }

  @Test func shouldMarkOnlyTheChaptersAWholeFileUpdateAddedOrChanged() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let first = try await harness.reads.listing(of: try Fixture.novel())
      #expect(ChapterMarks.marks(for: first, progress: nil).allSatisfy { $0.change == nil })

      let revised = NovelFixture().with { fixture in
        fixture.chapters[1].text = "# Static\n\nRevised."
        fixture.chapters.append(.numbered(3, "# Three\n\nNew."))
      }
      try await harness.add(revised)
      let updated = try await harness.reads.listing(of: try Fixture.novel())
      #expect(ChapterMarks.marks(for: updated, progress: nil).map(\.change) == [nil, .updated, .updated])

      try await harness.add(revised.with { $0.title = "Salt" })
      let renamed = try await harness.reads.listing(of: try Fixture.novel())
      #expect(ChapterMarks.marks(for: renamed, progress: nil).allSatisfy { $0.change == nil })
    }
  }

  @Test func shouldMarkOnlyTheFetchedChaptersOfAnUpdateThatKeepsTheOthersWithoutTheirBytes() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(
        NovelFixture().with { fixture in
          fixture.cover = nil
          fixture.characters = []
          fixture.scenes = []
        })
      let novel = try Fixture.novel()
      let kept = try #require(try await harness.reads.listing(of: novel).chapters.first?.record)
      let text = Data("# Static\n\nFetched from the catalog.".utf8)
      let package = ReadingPackage(
        novel: novel, revision: "catalog-2", title: "Salt & Static",
        chapters: [
          PackageChapter(keeping: kept, number: 1, title: kept.title, sourceID: kept.chapter, words: kept.words),
          PackageChapter(
            number: 2, title: "Static", sourceID: try Fixture.chapter("chapter-2"), sha256: ContentDigest.of(text), isVerified: true, words: 4, markdown: text),
        ])
      _ = try await harness.importer.apply(package, preview: try await harness.importer.preview(package))
      let listing = try await harness.reads.listing(of: novel)
      #expect(ChapterMarks.marks(for: listing, progress: nil).map(\.change) == [nil, .updated])
    }
  }

  @Test func shouldObserveTheMarksProgressAndBytesOfANovel() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let reads = ChapterReads(stores: harness.stores)
      var stream = reads.observeChapters(of: novel).makeAsyncIterator()

      let first = try #require(try await stream.next())
      #expect(first.isOnDevice)
      #expect(first.marks.map(\.state) == [.unread, .unread])
      #expect(first.bytesOnDevice == (try await harness.reads.storageSize(of: novel)))
      #expect(first.words == first.marks.map(\.words).reduce(0, +))

      let progress = try Fixture.progress(chapter: "chapter-2", millionths: 300_000)
      _ = try await harness.stores.main.write { transaction in try progress.create(in: &transaction) }
      let read = try #require(try await stream.next())
      #expect(read.marks.map(\.state) == [.read, .current])
      #expect(read.progress?.furthestChapterIndex == 1)

      _ = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
      let removed = try #require(try await stream.next())
      #expect(!removed.isOnDevice)
      #expect(removed.marks.isEmpty)
      #expect(removed.bytesOnDevice == 0)
      #expect(try await reads.chapters(of: novel) == removed)
    }
  }

  @Test func shouldCheckWhichFilesAreHeldOnlyWhenTheContentChangesNotWhenProgressIsSaved() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let checks = HeldChecks()
      let stores = harness.stores
      let reads = ChapterReads(stores: stores, policy: .standard) { ids async throws(ContentReadError) in
        await checks.count()
        return try await ContentBlobs.held(ids, in: stores)
      }
      var stream = reads.observeChapters(of: novel).makeAsyncIterator()
      _ = try #require(try await stream.next())

      let progress = try Fixture.progress(chapter: "chapter-2", millionths: 300_000)
      _ = try await harness.stores.main.write { transaction in try progress.create(in: &transaction) }
      let read = try #require(try await stream.next())
      #expect(read.marks.map(\.state) == [.read, .current])
      #expect(await checks.calls == 1)

      _ = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
      let removed = try #require(try await stream.next())
      #expect(removed.bytesOnDevice == 0)
      #expect(await checks.calls == 2)
    }
  }

  @Test func shouldMeasureTheStorageSummaryAgainOnlyWhenTheContentChanges() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let checks = HeldChecks()
      let stores = harness.stores
      let reads = StorageReads(stores: stores) { ids async throws(ContentReadError) in
        await checks.count()
        return try await ContentBlobs.held(ids, in: stores)
      }
      var stream = reads.observeSummary().makeAsyncIterator()
      _ = try #require(try await stream.next())

      _ = try await harness.stores.main.write { transaction in
        try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.status = .known(.finished) }
      }
      let finished = try #require(try await stream.next())
      #expect(finished.finished.map(\.novel) == [novel])
      #expect(await checks.calls == 1)
    }
  }
}

private actor HeldChecks {
  private(set) var calls = 0

  func count() {
    calls += 1
  }
}
