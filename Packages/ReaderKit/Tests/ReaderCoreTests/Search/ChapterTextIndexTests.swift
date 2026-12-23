import Foundation
import GRDB
import ShadowReading
import ShadowStore
import ShadowSync
import Synchronization
import Testing

@testable import ReaderCore

@Suite("Chapter text index", TestTimeLimit.standard)
struct ChapterTextIndexTests {
  private typealias Fixture = ReaderStoreFixture

  private let first = "# The Salt Road\n\nThe lamp flickered twice.\n\nCrème brûlée at the harbour café."
  private let second = "# Static\n\nThe radio hissed at dawn."

  @Test func shouldHaveTheTrigramTokenizerWithDiacriticRemoval() async throws {
    try await SearchHarness.with { searched in
      try await searched.index.index(novel: try Fixture.novel(), chapters: [try indexable("c-1", "Crème brûlée and CAFÉ")])
      #expect(try await searched.ftsMatches("\"creme\"") == 1)
      #expect(try await searched.ftsMatches("\"cafe\"") == 1)
      #expect(try await searched.ftsMatches("\"BRULEE\"") == 1)
      #expect(try await searched.ftsMatches("\"cr\"") == 0)
    }
  }

  @Test func shouldIndexEachParagraphWithTheReadersIdentity() async throws {
    try await SearchHarness.with { searched in
      let markdown = "# Title\n\nFirst **bold** paragraph.\n\n> Quoted line\n\n- one\n- two\n\n```\ncode\n```\n\n---\n\nLast paragraph."
      try await searched.index.index(novel: try Fixture.novel(), chapters: [try indexable("c-1", markdown)])
      let document = try MarkdownParser().chapter(markdown)
      let rows = try await searched.rows()
      #expect(rows.count == document.paragraphs.count)
      for (row, identity) in zip(rows, document.paragraphs) {
        let parts = row.split(separator: "/", maxSplits: 4, omittingEmptySubsequences: false)
        #expect(Int(parts[2]) == identity.index)
        #expect(String(parts[3]) == identity.hash.hex)
      }
      #expect(rows.contains { $0.hasSuffix("/First bold paragraph.") })
    }
  }

  @Test func shouldReindexAChapterOnlyWhenItsChecksumChanged() async throws {
    try await SearchHarness.with { searched in
      let novel = try Fixture.novel()
      let original = try indexable("c-1", first)
      #expect(try await searched.index.index(novel: novel, chapters: [original, try indexable("c-2", second)]).indexed == 2)
      let again = try await searched.index.index(novel: novel, chapters: [original, try indexable("c-2", second)])
      #expect(again.indexed == 0)
      #expect(again.unchanged == 2)
      let revised = try indexable("c-1", first + "\n\nA new paragraph.")
      let changed = try await searched.index.index(novel: novel, chapters: [revised, try indexable("c-2", second)])
      #expect(changed.indexed == 1)
      #expect(try await searched.rows().filter { $0.contains("/c-1/") }.count == 4)
      #expect(try await searched.ftsMatches("\"new paragraph\"") == 1)
    }
  }

  @Test func shouldRefuseTextThatDoesNotMatchItsChecksum() async throws {
    try await SearchHarness.with { searched in
      let wrong = IndexableChapter(chapter: try Fixture.chapter("c-1"), sha256: try Fixture.hash("a"), markdown: first)
      await #expect(throws: SearchIndexError.self) { try await searched.index.replaceChapter(novel: try Fixture.novel(), chapter: wrong) }
      #expect(try await searched.index.index(novel: try Fixture.novel(), chapters: [wrong]).failed.count == 1)
      #expect(try await searched.rows().isEmpty)
    }
  }

  @Test func shouldReplaceAChapterAndDropItsOldParagraphsFromTheIndex() async throws {
    try await SearchHarness.with { searched in
      let novel = try Fixture.novel()
      try await searched.index.index(novel: novel, chapters: [try indexable("c-1", first)])
      #expect(try await searched.index.replaceChapter(novel: novel, chapter: try indexable("c-1", "Only this now.")))
      #expect(try await searched.ftsMatches("\"lamp\"") == 0)
      #expect(try await searched.ftsMatches("\"only this\"") == 1)
    }
  }

  @Test func shouldKeepOtherNovelsWhenOneIsRemoved() async throws {
    try await SearchHarness.with { searched in
      let other = try Fixture.novel("tide-and-tin-77aa")
      try await searched.index.index(novel: try Fixture.novel(), chapters: [try indexable("c-1", first)])
      try await searched.index.index(novel: other, chapters: [try indexable("c-1", first)])
      try await searched.index.removeNovel(try Fixture.novel())
      let rows = try await searched.rows()
      #expect(!rows.isEmpty)
      #expect(rows.allSatisfy { $0.hasPrefix(other.text) })
      #expect(try await searched.ftsMatches("\"lamp\"") == 1)
      try await searched.index.removeChapters(novel: other, ids: [try Fixture.chapter("c-1")])
      #expect(try await searched.rows().isEmpty)
      #expect(try await searched.ftsMatches("\"lamp\"") == 0)
    }
  }

  @Test func shouldKeepADroppedChapterIndexedAndRemoveItOnlyWithTheNovel() async throws {
    try await SearchHarness.with { searched in
      let novel = try Fixture.novel()
      try await searched.add(.searchable([first, second]))
      let update = NovelFixture.searchable([first])
      let outcome = try await searched.add(update)
      #expect(outcome.noLongerInSource == [try Fixture.chapter("chapter-2")])
      let found = try await searched.search.search("radio hissed")
      #expect(found.groups.first?.passages.first?.chapter == (try Fixture.chapter("chapter-2")))
      try await searched.index.removeNovel(novel)
      #expect(try await searched.search.search("radio hissed").groups.isEmpty)
    }
  }

  @Test func shouldIndexAnImportedNovelAndReportItsStatus() async throws {
    try await SearchHarness.with { searched in
      let outcome = try await searched.harness.add(.searchable([first, second])).outcome
      let before = try await searched.index.status()
      #expect(before == IndexStatus(indexedChapters: 0, storedChapters: 2))
      let report = try await ChapterIndexer(index: searched.index).apply(outcome: outcome, reads: searched.harness.reads)
      #expect(report.indexed == 2)
      let after = try await searched.index.status()
      #expect(after == IndexStatus(indexedChapters: 2, storedChapters: 2))
      #expect(after.isComplete)
    }
  }

  @Test func shouldRebuildAfterAClearToWhatIncrementalIndexingProduced() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable([first, second]))
      try await searched.add(.searchable(id: "tide-and-tin-77aa", title: "Tide & Tin", author: nil, ["# Tin\n\nOnly here, 北京 and 東京."]))
      let paragraphs = try await searched.rows()
      let chapters = try await searched.chapterRows()
      let size = try await searched.index.searchIndexSize()
      #expect(size > 0)

      try await searched.index.clear()
      #expect(try await searched.index.searchIndexSize() == 0)
      #expect(try await searched.search.search("lamp").groups.isEmpty)
      #expect(try await searched.index.status().indexedChapters == 0)

      let report = try await searched.index.rebuild(from: searched.harness.reads)
      #expect(report.indexed == 3)
      #expect(try await searched.rows() == paragraphs)
      #expect(try await searched.chapterRows() == chapters)
      #expect(try await searched.index.rebuild(from: searched.harness.reads).indexed == 0)
    }
  }

  @Test func shouldPruneRowsOfARemovedDownloadOnRebuild() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable([first, second]))
      _ = try await ContentRemoval.removeDownload(of: try Fixture.novel(), in: searched.harness.stores)
      let report = try await searched.index.rebuild(from: searched.harness.reads)
      #expect(report.pruned == 2)
      #expect(try await searched.rows().isEmpty)
    }
  }

  @Test func shouldResumeACancelledRebuildWhereItStopped() async throws {
    try await SearchHarness.with { searched in
      let texts = (1...12).map { "# Chapter \($0)\n\nParagraph number \($0) of the long book." }
      let outcome = try await searched.harness.add(.searchable(texts)).outcome
      #expect(outcome.stored.count == 12)

      let cancelled = Task { try await searched.index.rebuild(from: searched.harness.reads) }
      cancelled.cancel()
      await expectCancelled { try await cancelled.value }
      #expect(try await searched.index.status().indexedChapters == 0)

      let handle = Mutex<Task<IndexingReport, any Error>?>(nil)
      let partial = Task {
        try await searched.index.rebuild(from: searched.harness.reads, batchSize: 3) { status in
          if status.indexedChapters >= 3 { handle.withLock { $0?.cancel() } }
        }
      }
      handle.withLock { $0 = partial }
      await expectCancelled { try await partial.value }
      let stopped = try await searched.index.status()
      #expect(stopped.indexedChapters >= 3)
      #expect(stopped.indexedChapters < 12)

      let resumed = try await searched.index.rebuild(from: searched.harness.reads, batchSize: 3)
      #expect(resumed.indexed == 12 - stopped.indexedChapters)
      #expect(try await searched.index.status() == IndexStatus(indexedChapters: 12, storedChapters: 12))
      #expect(try await searched.rows().count == 24)
    }
  }

  @Test func shouldSkipAChapterWhoseBlobIsNoLongerOnThisDevice() async throws {
    try await SearchHarness.with { searched in
      try await searched.harness.add(.searchable([first, second]))
      let novel = try Fixture.novel()
      let record = try #require(try await searched.harness.stores.content.read { try ChapterRecord.read(key: .chapter(novel, try Fixture.chapter("chapter-1")), in: $0) }.entry)
      let blob = try #require(record.record.blob)
      let url = try #require(try await searched.harness.stores.blobs(.content).localURL(of: blob))
      try Data("tampered".utf8).write(to: url)
      let report = try await searched.index.rebuild(from: searched.harness.reads)
      #expect(report.indexed == 1)
      #expect(report.failed == [ChapterReference(novel: novel, chapter: try Fixture.chapter("chapter-1"))])
    }
  }

  @Test func shouldIndexOneHundredLongChaptersQuickly() async throws {
    try await SearchHarness.with { searched in
      let words = ["lamp", "salt", "road", "radio", "harbour", "static", "winter", "morning", "ledger", "copper", "tide", "bell", "river", "ash", "gull"]
      var seed: UInt64 = 42
      func next() -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(seed >> 33)
      }
      let chapters = try (1...100).map { number -> IndexableChapter in
        let paragraphs = (0..<60).map { _ in (0..<50).map { _ in words[next() % words.count] }.joined(separator: " ") + "." }
        return try indexable("c-\(number)", "# Chapter \(number)\n\n" + paragraphs.joined(separator: "\n\n"))
      }
      try await searched.index.index(novel: try Fixture.novel(), chapters: chapters)
      #expect(try await searched.rows().count == 100 * 61)
      #expect(try await searched.index.searchIndexSize() > 0)
    }
  }

  @Test func shouldReportAChapterWithAWrongChecksumAsFailedAndIndexTheRest() async throws {
    try await SearchHarness.with { searched in
      let wrong = IndexableChapter(chapter: try Fixture.chapter("c-bad"), sha256: try Fixture.hash("a"), markdown: first)
      let report = try await searched.index.index(novel: try Fixture.novel(), chapters: [try indexable("c-1", first), wrong, try indexable("c-2", second)])
      #expect(report.indexed == 2)
      #expect(report.failed == [ChapterReference(novel: try Fixture.novel(), chapter: try Fixture.chapter("c-bad"))])
    }
  }

  @Test func shouldRefuseParagraphTextsThatDisagreeWithTheReadersHashes() throws {
    let document = try MarkdownParser().chapter("One.\n\nTwo.")
    let chapter = try Fixture.chapter("c-1")
    #expect(try ParagraphTexts.pair(document.paragraphs, document.paragraphTexts, chapter: chapter).count == 2)
    #expect(throws: SearchIndexError.self) { try ParagraphTexts.pair(document.paragraphs, ["One.", "Other."], chapter: chapter) }
    #expect(throws: SearchIndexError.self) { try ParagraphTexts.pair(document.paragraphs, ["One."], chapter: chapter) }
  }

  @Test func shouldWriteTheFinishedChaptersOfACancelledIndexRun() async throws {
    try await SearchHarness.with { searched in
      let handle = Mutex<Task<IndexingReport, any Error>?>(nil)
      let count = Mutex(0)
      let index = ChapterTextIndex(stores: searched.harness.stores, now: { Date() }) {
        if count.withLock({
          $0 += 1
          return $0
        }) == 2 {
          handle.withLock { $0?.cancel() }
        }
      }
      let chapters = [try indexable("c-1", first), try indexable("c-2", second), try indexable("c-3", "Third.")]
      let task = Task { try await index.index(novel: try Fixture.novel(), chapters: chapters) }
      handle.withLock { $0 = task }
      await expectCancelled { try await task.value }
      let rows = try await searched.chapterRows()
      #expect(rows.count == 2)
      #expect(rows.allSatisfy { !$0.contains("/c-3/") })
    }
  }

  @Test func shouldDropTheWholeIndexWhenItsFormatDiffers() async throws {
    try await SearchHarness.with { searched in
      let novel = try Fixture.novel()
      try await searched.index.index(novel: novel, chapters: [try indexable("c-1", first)])
      _ = try await searched.harness.stores.content.write { transaction in
        try transaction.database.execute(sql: "UPDATE \(SearchTables.chapter) SET format = 0")
      }
      try await searched.index.index(novel: novel, chapters: [try indexable("c-2", second)])
      #expect(try await searched.chapterRows().count == 1)
      #expect(try await searched.ftsMatches("\"lamp\"") == 0)
      #expect(try await searched.ftsMatches("\"radio\"") == 1)
    }
  }

  @Test func shouldDeleteTheStaleRowsOfAReplacedChapterThatNoLongerParses() async throws {
    try await SearchHarness.with { searched in
      let novel = try Fixture.novel()
      try await searched.index.index(novel: novel, chapters: [try indexable("c-1", first)])
      let huge = String(repeating: "x", count: MarkdownParser.defaultByteLimit + 1)
      #expect(try await searched.index.replaceChapter(novel: novel, chapter: try indexable("c-1", huge)) == false)
      #expect(try await searched.rows().isEmpty)
    }
  }
}
