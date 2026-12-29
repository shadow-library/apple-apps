import CoreGraphics
import Foundation
import OSLog
import Observation
import ReaderCore
import ShadowCore
import ShadowStore
import SwiftUI

nonisolated struct CoverBitmap: Sendable {
  let image: CGImage
  let origin: CoverCacheKey.Origin
}

@Observable
final class CoverRepository {
  static let memoryLimit = 64 * 1024 * 1024
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "covers")

  @ObservationIgnored private let supplied: any CoverImageSource
  @ObservationIgnored private let catalog: (any CoverImageSource)?
  @ObservationIgnored private let disk: CoverDiskCache?
  @ObservationIgnored private let memory = NSCache<NSString, CoverBitmapBox>()
  @ObservationIgnored private var artworks: [CoverRequest: ResolvedArtwork] = [:]
  @ObservationIgnored private var loading: [LoadKey: Task<CoverBitmap?, Never>] = [:]
  @ObservationIgnored private var writes: [UUID: Task<Void, Never>] = [:]
  @ObservationIgnored private var epoch = 0
  private var novelRevisions: [NovelID: Int] = [:]
  private var clears = 0

  init(supplied: any CoverImageSource, catalog: (any CoverImageSource)? = nil, disk: CoverDiskCache? = .standard) {
    self.supplied = supplied
    self.catalog = catalog
    self.disk = disk
    memory.totalCostLimit = Self.memoryLimit
  }

  static func generatedOnly() -> CoverRepository {
    CoverRepository(supplied: NoCoverImages(), disk: nil)
  }

  func revision(of novel: NovelID) -> CoverRevision {
    CoverRevision(clears: clears, novel: novelRevisions[novel] ?? 0)
  }

  func cached(_ request: CoverRequest, pixels: CoverPixels) -> CoverBitmap? {
    guard let artwork = artworks[request] else { return memory.object(forKey: Self.name(.generated(request.spec, pixels: pixels)))?.bitmap }
    return memory.object(forKey: Self.name(artwork.key(pixels: pixels) ?? .generated(request.spec, pixels: pixels)))?.bitmap
  }

  func load(_ request: CoverRequest, pixels: CoverPixels, scale: CGFloat) async -> CoverBitmap? {
    let key = LoadKey(request: request, pixels: pixels, epoch: epoch, revision: novelRevisions[request.novel] ?? 0)
    if let running = loading[key] { return await running.value }
    let task = Task { await resolve(request, pixels: pixels, scale: scale, epoch: key.epoch) }
    loading[key] = task
    let bitmap = await task.value
    if loading[key] == task { loading[key] = nil }
    return bitmap
  }

  func cacheSize() async -> Int {
    await disk?.size() ?? 0
  }

  /// Loads and disk writes begun before the clear finish or stop first, so none of them can put a file back after it.
  func clearCache() async {
    epoch += 1
    let running = Array(loading.values)
    loading.removeAll()
    for task in running { task.cancel() }
    for task in running { _ = await task.value }
    for write in Array(writes.values) { await write.value }
    memory.removeAllObjects()
    artworks.removeAll()
    await disk?.clear()
    clears += 1
  }

  func forget(_ novel: NovelID) {
    artworks = artworks.filter { $0.key.novel != novel }
    novelRevisions[novel, default: 0] += 1
  }

  /// Browse asks for a cover by the revision its catalog lists, which may be found before that revision is on this device.
  func follow(_ content: VaultStore) async {
    var last: [NovelID: String?]?
    do {
      for try await revisions in content.observeReads(Self.downloadedRevisions) {
        if let last { for novel in Set(last.keys).union(revisions.keys) where last[novel] != revisions[novel] { forget(novel) } }
        last = revisions
      }
    } catch {
      Self.log.error("following downloads for covers stopped: \((error as? any ShadowError)?.code ?? "unknown", privacy: .public)")
    }
  }

  @Sendable
  private nonisolated static func downloadedRevisions(_ transaction: ReadTransaction) throws -> [NovelID: String?] {
    let books = try BookRecord.listing(in: transaction).entries.filter { !$0.isRemoved }
    return Dictionary(books.map { ($0.record.novel, $0.record.revision) }) { first, _ in first }
  }

  private func resolve(_ request: CoverRequest, pixels: CoverPixels, scale: CGFloat, epoch: Int) async -> CoverBitmap? {
    let artwork = await artwork(for: request)
    if case .found(let found, let origin) = artwork, let bitmap = await bitmap(of: found, origin: origin, pixels: pixels, epoch: epoch) { return bitmap }
    return await generated(request.spec, pixels: pixels, scale: scale, epoch: epoch)
  }

  private func artwork(for request: CoverRequest) async -> ResolvedArtwork {
    if let known = artworks[request] { return known }
    let revision = revision(of: request.novel)
    let resolved: ResolvedArtwork
    if let found = await supplied.artwork(for: request.novel) {
      resolved = .found(found, .supplied)
    } else if let catalog, let found = await catalog.artwork(for: request.novel) {
      resolved = .found(found, .catalog)
    } else {
      resolved = .none
    }
    if revision == self.revision(of: request.novel) { artworks[request] = resolved }
    return resolved
  }

  private func bitmap(of artwork: CoverArtwork, origin: CoverCacheKey.Origin, pixels: CoverPixels, epoch: Int) async -> CoverBitmap? {
    let key = CoverCacheKey.artwork(artwork, origin: origin, pixels: pixels)
    if let hit = await stored(key) { return hit }
    let source = origin == .catalog ? catalog : supplied
    guard let data = await source?.data(of: artwork), let image = await CoverBitmapDecoder.downsample(data, toFill: pixels) else { return nil }
    return remember(image, key: key, epoch: epoch)
  }

  private func generated(_ spec: GenericCoverSpec, pixels: CoverPixels, scale: CGFloat, epoch: Int) async -> CoverBitmap? {
    let key = CoverCacheKey.generated(spec, pixels: pixels)
    if let hit = await stored(key) { return hit }
    guard let image = GeneratedCoverRenderer.render(spec, pixels: pixels, scale: scale) else { return nil }
    return remember(image, key: key, epoch: epoch)
  }

  private func stored(_ key: CoverCacheKey) async -> CoverBitmap? {
    if let hit = memory.object(forKey: Self.name(key)) { return hit.bitmap }
    guard let image = await disk?.image(for: key) else { return nil }
    let bitmap = CoverBitmap(image: image, origin: key.origin)
    memory.setObject(CoverBitmapBox(bitmap), forKey: Self.name(key), cost: Self.cost(of: image))
    return bitmap
  }

  private func remember(_ image: CGImage, key: CoverCacheKey, epoch: Int) -> CoverBitmap {
    let bitmap = CoverBitmap(image: image, origin: key.origin)
    guard epoch == self.epoch, !Task.isCancelled else { return bitmap }
    memory.setObject(CoverBitmapBox(bitmap), forKey: Self.name(key), cost: Self.cost(of: image))
    guard let disk else { return bitmap }
    let id = UUID()
    writes[id] = Task {
      await disk.store(image, for: key)
      writes[id] = nil
    }
    return bitmap
  }

  private static func name(_ key: CoverCacheKey) -> NSString { key.fileName as NSString }

  private static func cost(of image: CGImage) -> Int { image.bytesPerRow * image.height }
}

struct CoverRevision: Hashable {
  let clears: Int
  let novel: Int
}

private struct LoadKey: Hashable {
  let request: CoverRequest
  let pixels: CoverPixels
  let epoch: Int
  let revision: Int
}

private enum ResolvedArtwork {
  case found(CoverArtwork, CoverCacheKey.Origin)
  case none

  func key(pixels: CoverPixels) -> CoverCacheKey? {
    guard case .found(let artwork, let origin) = self else { return nil }
    return .artwork(artwork, origin: origin, pixels: pixels)
  }
}

private final class CoverBitmapBox {
  let bitmap: CoverBitmap

  init(_ bitmap: CoverBitmap) {
    self.bitmap = bitmap
  }
}

enum GeneratedCoverRenderer {
  static func render(_ spec: GenericCoverSpec, pixels: CoverPixels, scale: CGFloat) -> CGImage? {
    let scale = max(scale, 1)
    let size = CGSize(width: CGFloat(pixels.width) / scale, height: CGFloat(pixels.height) / scale)
    let renderer = ImageRenderer(
      content: GeneratedCover(spec: spec)
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .light))
    renderer.scale = scale
    renderer.isOpaque = true
    return renderer.cgImage
  }
}
