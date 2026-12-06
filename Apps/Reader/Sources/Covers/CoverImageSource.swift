import Foundation
import ReaderCore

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

nonisolated struct ContentCoverImages: CoverImageSource {
  let reads: ContentReads

  func artwork(for novel: NovelID) async -> CoverArtwork? {
    guard let image = await cover(of: novel) else { return nil }
    return CoverArtwork(novel: novel, digest: image.sha256.hex)
  }

  func data(of artwork: CoverArtwork) async -> Data? {
    guard let image = await cover(of: artwork.novel), image.sha256.hex == artwork.digest else { return nil }
    return try? await reads.data(of: image)
  }

  private func cover(of novel: NovelID) async -> BookImageRecord? {
    guard let listing = try? await reads.listing(of: novel) else { return nil }
    return listing.images.first { $0.role.known == .cover && $0.blob != nil }
  }
}
