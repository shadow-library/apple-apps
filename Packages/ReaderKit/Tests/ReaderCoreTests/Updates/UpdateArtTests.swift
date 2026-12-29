import Foundation
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("Updated art", TestTimeLimit.standard)
struct UpdateArtTests {
  private static func novel(_ revision: String, cover: Data, portrait: Data) -> SiteNovel {
    SiteNovel().with {
      $0.revision = revision
      $0.images = [SiteImage(role: "cover", chapter: nil, data: cover), SiteImage(role: "character", chapter: nil, data: portrait)]
      $0.gallery = [NovelManifest.GalleryEntry(kind: "character", role: nil, name: "Mara", description: nil, firstChapter: nil, images: ["image-1"])]
    }
  }

  private static func big(_ seed: UInt8) -> Data { FixtureImages.png + Data(repeating: seed, count: 900_000) }

  @Test(arguments: [false, true]) func shouldKeepUpdatedArtAfterAReopen(isLarge: Bool) async throws {
    try await UpdateHarness.run { harness in
      let art = { (seed: UInt8) in isLarge ? Self.big(seed) : SiteImage.png(seed) }
      let old = Self.novel("rev-1", cover: art(1), portrait: art(40))
      let new = Self.novel("rev-2", cover: art(80), portrait: art(120))
      try harness.site.publish([old])
      try await harness.followAndDownload(old)
      try harness.site.publish([new])
      let engine = harness.engine()
      let update = try #require(try await engine.check().available.first)
      try await engine.apply(update)

      let reopened = try ReaderStores.open(in: try ReaderVault(directory: harness.root))
      for stores in [harness.stores, reopened] {
        let reads = ContentReads(stores: stores)
        let id = try ReaderStoreFixture.novel(old.id)
        let cover = try #require(try await CoverReads(stores: stores).cover(of: id))
        #expect(try await reads.data(of: cover) == art(80))
        let listing = try await reads.listing(of: id)
        #expect(listing.images.count == 2)
        let picture = try #require(listing.gallery.first?.pictures.first)
        #expect(try await reads.data(of: picture.image) == art(120))
      }
    }
  }

  @Test func shouldKeepUpdatedArtThroughRelaunchesCleanUpsAndMoreUpdates() async throws {
    try await UpdateHarness.run { harness in
      let id = try ReaderStoreFixture.novel(SiteNovel().id)
      let first = Self.novel("rev-1", cover: SiteImage.png(1), portrait: SiteImage.png(40))
      try harness.site.publish([first])
      try await harness.followAndDownload(first)
      let steps: [(String, UInt8, UInt8)] = [("rev-2", 80, 120), ("rev-3", 1, 40), ("rev-4", 80, 41), ("rev-5", 5, 120)]
      for (revision, cover, portrait) in steps {
        try harness.site.publish([Self.novel(revision, cover: SiteImage.png(cover), portrait: SiteImage.png(portrait))])
        let update = try #require(try await harness.engine().check().available.first)
        try await harness.engine().apply(update)
        let stores = try ReaderStores.open(in: try ReaderVault(directory: harness.root))
        _ = try await ContentRelease.releaseUnused(in: stores, olderThan: .zero)
        #expect(try await harness.engine().check().available.isEmpty)
        let shown = try #require(try await CoverReads(stores: stores).cover(of: id))
        #expect(try await ContentReads(stores: stores).data(of: shown) == SiteImage.png(cover), "\(revision)")
        let picture = try #require(try await ContentReads(stores: stores).listing(of: id).gallery.first?.pictures.first)
        #expect(try await ContentReads(stores: stores).data(of: picture.image) == SiteImage.png(portrait), "\(revision)")
        let thumb = try #require(try await CoverReads(stores: stores).thumbnail(of: id))
        #expect(try await CoverReads(stores: stores).thumbnailData(thumb) == SiteImage.png(cover), "\(revision)")
      }
    }
  }

  @Test func shouldNotCallANovelUpToDateBeforeCheckingItAgainOnceFollowed() async throws {
    try await UpdateHarness.run { harness in
      let id = try ReaderStoreFixture.novel(SiteNovel().id)
      let old = Self.novel("rev-1", cover: SiteImage.png(1), portrait: SiteImage.png(40))
      let new = Self.novel("rev-2", cover: SiteImage.png(80), portrait: SiteImage.png(120))
      try harness.site.publish([old])
      let engine = harness.engine()
      try await engine.follow(try harness.site.entry(old), from: harness.source)
      try await LibraryWrites(stores: harness.stores, clock: { UpdateHarness.now }).follow(id, false)
      try await engine.apply(try await engine.update(for: id))
      try harness.site.publish([new])

      try await engine.follow(try harness.site.entry(old), from: harness.source)
      #expect(try await engine.list().items.first?.state == .notChecked)

      let update = try #require(try await engine.check().available.first)
      try await engine.apply(update)
      let cover = try #require(try await CoverReads(stores: harness.stores).cover(of: id))
      #expect(try await harness.reads.data(of: cover) == SiteImage.png(80))
    }
  }
}
