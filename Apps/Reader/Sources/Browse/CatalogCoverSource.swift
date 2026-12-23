import Foundation
import ReaderCore
import ShadowStore

/// A shard entry names its cover without a hash, so the manifest's image entry (and its SHA-256) is what a cover is verified against.
nonisolated struct CatalogCoverSource: CoverImageSource {
  let service: CatalogService
  var directory: URL = FileManager.default.temporaryDirectory.appending(path: "com.shadow.apps.reader.catalog-covers", directoryHint: .isDirectory)

  func artwork(for novel: NovelID) async -> CoverArtwork? {
    guard let found = await cover(of: novel) else { return nil }
    return CoverArtwork(novel: novel, digest: found.image.sha256.hex)
  }

  func data(of artwork: CoverArtwork) async -> Data? {
    guard let found = await cover(of: artwork.novel), found.image.sha256.hex == artwork.digest else { return nil }
    let folder = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: folder) }
    guard let file = try? await service.fetchFile(found.image.download, from: found.source, into: folder) else { return nil }
    return try? Data(contentsOf: file)
  }

  private enum Standing {
    case browsing
    case linked(UUID)
    case imported
  }

  private struct Found {
    let source: CatalogSourceSummary
    let image: NovelManifest.Image
  }

  /// A novel in the library asks only its linked catalog, and a file-imported one asks none; only a novel seen just in Browse is looked up in the
  /// mirrors, which costs no request until one lists it.
  private func cover(of novel: NovelID) async -> Found? {
    guard let sources = try? await service.sources(), !sources.isEmpty else { return nil }
    let standing = try? await service.stores.main.read { transaction -> Standing in
      guard let entry = try WorkRecord.read(key: .work(novel), in: transaction).entry, !entry.isRemoved else { return .browsing }
      return entry.record.source.map { .linked($0.source) } ?? .imported
    }
    let candidates: [CatalogSourceSummary]
    switch standing {
    case nil, .imported: return nil
    case .browsing: candidates = sources
    case .linked(let linked):
      guard let source = sources.first(where: { $0.id == linked }) else { return nil }
      candidates = [source]
    }
    for source in candidates {
      guard let entry = try? await service.entry(novel, source: source.id), let listed = entry.cover else { continue }
      guard let manifest = try? await service.manifest(of: entry, source: source) else { continue }
      let covers = manifest.images.filter { $0.role == .cover }
      if let image = covers.first(where: { $0.path == listed }) ?? covers.first { return Found(source: source, image: image) }
    }
    return nil
  }
}
