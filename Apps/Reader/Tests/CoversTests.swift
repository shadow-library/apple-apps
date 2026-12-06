import CoreGraphics
import Foundation
import ReaderCore
import Testing

@testable import Reader

@Suite("Covers", TestTimeLimit.quick)
struct CoversTests {
  private func spec(title: String = "The Glass Stair", tag: String? = "mystery") throws -> GenericCoverSpec {
    GenericCoverSpec(novelID: try LibraryHarness.novel("glass-stair"), title: title, author: "Ada Vale", firstTag: tag)
  }

  @Test("should bucket requested sizes so nearby sizes share a rendering")
  func shouldBucketPixels() {
    let small = CoverPixels(points: 90, scale: 2)
    let near = CoverPixels(points: 94, scale: 2)

    #expect(small == near)
    #expect(small.height == small.width * 4 / 3)
    #expect(CoverPixels(points: 200, scale: 2).width > small.width)
  }

  @Test("should key a generated cover by everything that changes its drawing, the palette included")
  func shouldKeyGeneratedCovers() throws {
    let pixels = CoverPixels(points: 96, scale: 2)
    let key = CoverCacheKey.generated(try spec(), pixels: pixels)

    #expect(key.fileName == CoverCacheKey.generated(try spec(), pixels: pixels).fileName)
    #expect(key.fileName != CoverCacheKey.generated(try spec(title: "Salt Road"), pixels: pixels).fileName)
    #expect(key.fileName != CoverCacheKey.generated(try spec(), pixels: CoverPixels(points: 200, scale: 2)).fileName)
    #expect(key.identity.contains(CoverCacheKey.paletteFingerprint))
  }

  @Test("should keep supplied and generated covers apart")
  func shouldSeparateOrigins() throws {
    let pixels = CoverPixels(points: 96, scale: 2)
    let artwork = CoverArtwork(novel: try LibraryHarness.novel("glass-stair"), digest: String(repeating: "a", count: 64))

    #expect(CoverCacheKey.artwork(artwork, origin: .supplied, pixels: pixels).fileName != CoverCacheKey.artwork(artwork, origin: .catalog, pixels: pixels).fileName)
  }

  @Test("should draw covers only from colours that are the same in light and dark")
  func shouldUseSchemeIndependentPalette() {
    #expect(GeneratedCoverPalette.isSchemeIndependent)
  }

  @Test("should store, measure and clear rendered covers")
  func shouldRoundTripDiskCache() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("reader-covers-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = CoverDiskCache(directory: directory)
    let pixels = CoverPixels(points: 16, scale: 1)
    let key = CoverCacheKey.generated(try spec(), pixels: pixels)
    let image = try #require(Self.image(width: pixels.width, height: pixels.height))

    #expect(await cache.image(for: key) == nil)
    await cache.store(image, for: key)

    #expect(await cache.image(for: key)?.width == pixels.width)
    #expect(await cache.size() > 0)
    await cache.clear()
    #expect(await cache.image(for: key) == nil)
    #expect(await cache.size() == 0)
  }

  @Test("should downsample supplied artwork to the size it fills")
  func shouldDownsample() async throws {
    let image = try #require(Self.image(width: 600, height: 800))
    let data = try #require(CoverEncoding.jpeg.encode(image))

    let decoded = try #require(await CoverBitmapDecoder.downsample(data, toFill: CoverPixels(points: 48, scale: 2)))

    #expect(decoded.width < 600)
    #expect(decoded.width >= CoverPixels(points: 48, scale: 2).width)
  }

  @Test("should evict the covers least recently shown once the cache is over its limit")
  func shouldEvictLeastRecentlyShown() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("reader-covers-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let pixels = CoverPixels(points: 16, scale: 1)
    let image = try #require(Self.image(width: pixels.width, height: pixels.height))
    let keys = try ["A", "B", "C"].map { CoverCacheKey.generated(try spec(title: $0), pixels: pixels) }
    var cache = CoverDiskCache(directory: directory)
    await cache.store(image, for: keys[0])
    let one = await cache.size()
    cache.limit = one * 2 + one / 2

    await cache.store(image, for: keys[1])
    #expect(await cache.image(for: keys[0]) != nil)
    await cache.store(image, for: keys[2])

    #expect(await cache.image(for: keys[1]) == nil)
    #expect(await cache.image(for: keys[0]) != nil)
    #expect(await cache.image(for: keys[2]) != nil)
  }

  @Test("should store supplied art as JPEG and generated covers as PNG")
  func shouldPickEncodingByOrigin() throws {
    let pixels = CoverPixels(points: 96, scale: 2)
    let artwork = CoverArtwork(novel: try LibraryHarness.novel("glass-stair"), digest: String(repeating: "b", count: 64))

    #expect(CoverCacheKey.artwork(artwork, origin: .supplied, pixels: pixels).fileName.hasSuffix(".jpg"))
    #expect(CoverCacheKey.generated(try spec(), pixels: pixels).fileName.hasSuffix(".png"))
  }

  static func image(width: Int, height: Int) -> CGImage? {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.setFillColor(red: 0.2, green: 0.3, blue: 0.4, alpha: 1)
    context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context?.makeImage()
  }
}
