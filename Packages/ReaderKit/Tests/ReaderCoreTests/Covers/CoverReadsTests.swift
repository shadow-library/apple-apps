import Foundation
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("Cover reads", TestTimeLimit.standard)
struct CoverReadsTests {
  private typealias Fixture = ReaderStoreFixture

  @Test func shouldReadADownloadedNovelsCoverImage() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let covers = CoverReads(stores: harness.stores)

      let cover = try #require(try await covers.cover(of: novel))

      #expect(cover.role.known == .cover)
      #expect(try await harness.reads.data(of: cover) == FixtureImages.png)
      #expect(try await covers.cover(of: try Fixture.novel("no-such-novel")) == nil)
    }
  }

  @Test func shouldKeepTheWorksThumbnailForANovelWhoseDownloadAndPlaceInTheLibraryAreGone() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture())
      let novel = try Fixture.novel()
      let covers = CoverReads(stores: harness.stores)
      _ = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
      _ = try await harness.stores.main.write { transaction in try WorkRecord.remove(ReaderKey.work(novel).ref, in: &transaction) }

      #expect(try await covers.cover(of: novel) == nil)
      let thumb = try #require(try await covers.thumbnail(of: novel))
      #expect(try await covers.thumbnailData(thumb) == FixtureImages.png)
    }
  }

  @Test func shouldHaveNoThumbnailForANovelWithoutACover() async throws {
    try await ImportHarness.withStores { harness in
      try await harness.add(NovelFixture().with { $0.cover = nil })
      let covers = CoverReads(stores: harness.stores)

      #expect(try await covers.thumbnail(of: try Fixture.novel()) == nil)
      #expect(try await covers.cover(of: try Fixture.novel()) == nil)
      #expect(try await covers.thumbnailData(try Fixture.blob()) == nil)
    }
  }
}
