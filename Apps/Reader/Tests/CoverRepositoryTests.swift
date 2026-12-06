import CoreGraphics
import Foundation
import ReaderCore
import Testing

@testable import Reader

actor CountingCoverSource: CoverImageSource {
  private let found: Bool
  private let image: Data?
  private(set) var artworkCalls = 0
  private(set) var dataCalls = 0

  init(found: Bool, image: Data?) {
    self.found = found
    self.image = image
  }

  func artwork(for novel: NovelID) async -> CoverArtwork? {
    artworkCalls += 1
    return found ? CoverArtwork(novel: novel, digest: String(repeating: "c", count: 64)) : nil
  }

  func data(of artwork: CoverArtwork) async -> Data? {
    dataCalls += 1
    return image
  }
}

@MainActor
@Suite("CoverRepository", TestTimeLimit.standard)
struct CoverRepositoryTests {
  private let pixels = CoverPixels(points: 48, scale: 2)

  private func request() throws -> CoverRequest {
    CoverRequest(novel: try LibraryHarness.novel("glass-stair"), title: "The Glass Stair", author: "Ada Vale", firstTag: "mystery", revision: "r1")
  }

  private func photo() throws -> Data {
    let image = try #require(CoversTests.image(width: 300, height: 400))
    return try #require(CoverEncoding.jpeg.encode(image))
  }

  private func withDisk(_ body: (CoverDiskCache) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("reader-cover-repo-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await body(CoverDiskCache(directory: directory))
  }

  @Test("should prefer the file's own cover and never ask the catalog then")
  func shouldPreferSuppliedCover() async throws {
    let supplied = CountingCoverSource(found: true, image: try photo())
    let catalog = CountingCoverSource(found: true, image: try photo())
    let covers = CoverRepository(supplied: supplied, catalog: catalog, disk: nil)

    let bitmap = await covers.load(try request(), pixels: pixels, scale: 2)

    #expect(bitmap?.origin == .supplied)
    #expect(await catalog.artworkCalls == 0)
  }

  @Test("should fall back to the catalog, then to a generated cover")
  func shouldFallBackInOrder() async throws {
    let catalog = CountingCoverSource(found: true, image: try photo())
    let withCatalog = CoverRepository(supplied: CountingCoverSource(found: false, image: nil), catalog: catalog, disk: nil)
    let generatedOnly = CoverRepository(supplied: CountingCoverSource(found: false, image: nil), catalog: nil, disk: nil)
    let undecodable = CoverRepository(supplied: CountingCoverSource(found: true, image: Data("not an image".utf8)), disk: nil)

    #expect(await withCatalog.load(try request(), pixels: pixels, scale: 2)?.origin == .catalog)
    #expect(await generatedOnly.load(try request(), pixels: pixels, scale: 2)?.origin == .generated)
    #expect(await undecodable.load(try request(), pixels: pixels, scale: 2)?.origin == .generated)
  }

  @Test("should read a cover once for loads that overlap")
  func shouldCoalesceOverlappingLoads() async throws {
    let supplied = CountingCoverSource(found: true, image: try photo())
    let covers = CoverRepository(supplied: supplied, disk: nil)
    let request = try request()

    async let first = covers.load(request, pixels: pixels, scale: 2)
    async let second = covers.load(request, pixels: pixels, scale: 2)
    let results = await [first, second]

    #expect(results.allSatisfy { $0?.origin == .supplied })
    #expect(await supplied.dataCalls == 1)
    #expect(covers.cached(request, pixels: pixels)?.origin == .supplied)
  }

  @Test("should empty both caches on clear and read the cover again afterwards")
  func shouldClear() async throws {
    try await withDisk { disk in
      let supplied = CountingCoverSource(found: true, image: try photo())
      let covers = CoverRepository(supplied: supplied, disk: disk)
      let request = try request()
      let before = covers.revision(of: request.novel)
      _ = await covers.load(request, pixels: pixels, scale: 2)

      await covers.clearCache()

      #expect(await disk.size() == 0)
      #expect(covers.cached(request, pixels: pixels) == nil)
      #expect(covers.revision(of: request.novel) != before)
      _ = await covers.load(request, pixels: pixels, scale: 2)
      #expect(await supplied.dataCalls == 2)
      #expect(await supplied.artworkCalls == 2)
    }
  }

  @Test("should forget one novel without touching another")
  func shouldForgetOneNovel() async throws {
    let covers = CoverRepository.generatedOnly()
    let novel = try LibraryHarness.novel("glass-stair")
    let other = try LibraryHarness.novel("salt-road")
    let otherBefore = covers.revision(of: other)
    let before = covers.revision(of: novel)

    covers.forget(novel)

    #expect(covers.revision(of: novel) != before)
    #expect(covers.revision(of: other) == otherBefore)
  }
}
