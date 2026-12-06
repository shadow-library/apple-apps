import Foundation
import ShadowStore
import ShadowSync
import Testing

@testable import ReaderCore

@Suite("Content reads", TestTimeLimit.standard)
struct ContentReadsTests {
  private typealias Fixture = ReaderStoreFixture

  private let other = NovelFixture().with {
    $0.id = "tide-and-tin-77aa"
    $0.chapters = [.numbered(1, NovelFixture().chapters[0].text), .numbered(2, "# Tin\n\nOnly here.")]
    $0.cover = nil
    $0.characters = []
    $0.scenes = []
  }

  private func chapterFile(_ chapter: String, in harness: ImportHarness) async throws -> URL {
    let novel = try Fixture.novel()
    let id = try Fixture.chapter(chapter)
    let record = try #require(try await harness.stores.content.read { transaction in try ChapterRecord.read(key: .chapter(novel, id), in: transaction) }.entry)
    let blob = try #require(record.record.blob)
    return try #require(try await harness.stores.blobs(.content).localURL(of: blob))
  }

  private func expect(_ expected: String, reading chapter: String, in harness: ImportHarness) async throws {
    do {
      _ = try await harness.text(chapter)
      Issue.record("chapter \(chapter) was read")
    } catch {
      #expect((error as? ContentReadError)?.code == expected)
    }
  }

  @Test func shouldRefuseAChapterWhoseBytesNoLongerMatchItsChecksum() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      try Data("# Static\n\nTampered.".utf8).write(to: try await chapterFile("chapter-2", in: harness))
      try await expect("reader_content.corrupt", reading: "chapter-2", in: harness)
      #expect(try await harness.text("chapter-1") == NovelFixture().chapters[0].text)
    }
  }

  @Test func shouldSayAChapterIsNotOnThisDeviceWhenItsBlobIsGone() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      try FileManager.default.removeItem(at: try await chapterFile("chapter-1", in: harness))
      try await expect("reader_content.not_on_device", reading: "chapter-1", in: harness)
      try await expect("reader_content.absent", reading: "chapter-9", in: harness)
    }
  }

  @Test func shouldCountEachHeldBlobOnce() async throws {
    try await ImportHarness.withStores { harness in
      let fixture = NovelFixture().with { $0.chapters[1].text = $0.chapters[0].text }
      try await harness.add(fixture)
      let expected = fixture.chapters[0].text.utf8.count + FixtureImages.png.count + FixtureImages.jpeg.count + FixtureImages.gif.count
      #expect(try await harness.reads.storageSize(of: try Fixture.novel()) == expected)
    }
  }

  @Test func shouldRemoveADownloadAndKeepTheLibrarysRecordsAndSharedBlobs() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      try await harness.add(other)
      let novel = try Fixture.novel()
      let progress = try Fixture.progress(chapter: "chapter-2")
      _ = try await harness.stores.main.write { transaction in try progress.create(in: &transaction) }
      let shared = try #require(try await chapterBlob("chapter-1", of: novel, in: harness))

      let removed = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
      #expect(removed.chapters == 2)
      #expect(removed.images == 3)
      #expect(removed.shared == [shared])
      #expect(removed.released.count == 4)
      #expect(!removed.released.contains(shared))

      #expect(try await harness.reads.hasContent(novel) == false)
      #expect(try await harness.reads.storageSize(of: novel) == 0)
      #expect(try await harness.reads.listing(of: novel).chapters.isEmpty)
      try await expect("reader_content.not_on_device", reading: "chapter-1", in: harness)
      #expect(try await harness.text("chapter-1", of: other) == other.chapters[0].text)

      let (work, stored) = try await harness.stores.main.read { transaction in
        (try WorkRecord.read(key: .work(novel), in: transaction).entry, try ReadingProgressRecord.read(progress.ref, in: transaction).entry)
      }
      #expect(work?.isRemoved == false)
      #expect(stored?.record == progress)
      let status = try await harness.stores.main.read { transaction in try ReadingStatusRecord.read(key: .status(novel), in: transaction).entry }
      #expect(status != nil)
    }
  }

  @Test func shouldBringTheContentBackWhenTheFileIsImportedAfterARemoval() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      _ = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
      let (preview, outcome) = try await harness.add(NovelFixture())
      #expect(preview.isUpdate)
      #expect(preview.newCount == 2)
      #expect(outcome.stored.count == 2)
      #expect(try await harness.reads.hasContent(novel))
      #expect(try await harness.text("chapter-2") == NovelFixture().chapters[1].text)
      #expect(try await harness.reads.listing(of: novel).images.count == 3)
    }
  }

  private func chapterBlob(_ chapter: String, of novel: NovelID, in harness: ImportHarness) async throws -> BlobID? {
    let id = try Fixture.chapter(chapter)
    return try await harness.stores.content.read { transaction in try ChapterRecord.read(key: .chapter(novel, id), in: transaction) }.entry?.record.blob
  }
}
