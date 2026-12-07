import Foundation
import ReaderCore
import ShadowSync

nonisolated struct CoverArtwork: Hashable, Sendable {
  let novel: NovelID
  let digest: String
}

nonisolated protocol CoverImageSource: Sendable {
  func artwork(for novel: NovelID) async -> CoverArtwork?
  func data(of artwork: CoverArtwork) async -> Data?
}

nonisolated struct NoCoverImages: CoverImageSource {
  func artwork(for novel: NovelID) async -> CoverArtwork? { nil }

  func data(of artwork: CoverArtwork) async -> Data? { nil }
}

/// The downloaded cover first; without one, the work's thumbnail, which a novel not on this device keeps. A thumbnail this device does not hold yet comes
/// through `fetchThumbnail` (the sync runtime's fetch), when there is one.
nonisolated struct ContentCoverImages: CoverImageSource {
  let reads: ContentReads
  var fetchThumbnail: (@Sendable (BlobID) async -> Data?)?

  init(reads: ContentReads, fetchThumbnail: (@Sendable (BlobID) async -> Data?)? = nil) {
    self.reads = reads
    self.fetchThumbnail = fetchThumbnail
  }

  private var covers: CoverReads { CoverReads(stores: reads.stores) }

  func artwork(for novel: NovelID) async -> CoverArtwork? {
    if let image = try? await covers.cover(of: novel) { return CoverArtwork(novel: novel, digest: image.sha256.hex) }
    guard let thumb = try? await covers.thumbnail(of: novel) else { return nil }
    return CoverArtwork(novel: novel, digest: Self.identity(of: thumb))
  }

  func data(of artwork: CoverArtwork) async -> Data? {
    if let image = try? await covers.cover(of: artwork.novel) {
      guard image.sha256.hex == artwork.digest else { return nil }
      return try? await reads.data(of: image)
    }
    guard let thumb = try? await covers.thumbnail(of: artwork.novel), Self.identity(of: thumb) == artwork.digest else { return nil }
    if let held = try? await covers.thumbnailData(thumb) { return held }
    return await fetchThumbnail?(thumb)
  }

  private static func identity(of thumb: BlobID) -> String { "thumbnail-\(thumb.description)" }
}
