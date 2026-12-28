import Foundation
import ShadowNetworking
import ShadowReading
import Synchronization

@testable import ReaderCore

extension CatalogServer: DownloadTransport {
  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    try await stream(request)
  }
}

struct SiteImage {
  var role: String
  var chapter: String?
  var data: Data
  var file: String?
  var caption: String?

  static func png(_ seed: UInt8) -> Data {
    FixtureImages.png + Data([seed, seed &+ 1, seed &+ 2])
  }
}

struct SiteNovel {
  var id = "salt-and-static-3f1c"
  var directory = "novels"
  var title = "Salt & Static"
  var author: String? = "Ines Okafor"
  var tags = ["sci-fi"]
  var revision = "rev-1"
  var chapters: [FixtureChapter] = [
    .numbered(1, "# The Salt Road\n\nThe lamp flickered twice.\n\nThe tide came in."), .numbered(2, "# Static\n\nThe radio hissed at dawn."),
  ]
  var images: [SiteImage] = []
  var gallery: [NovelManifest.GalleryEntry] = []
  var wiki: String?
  var offersBundle = false

  var folder: String { "\(directory)/\(id)" }
  var manifestPath: String { "\(folder)/novel.json" }

  func chapterPath(_ chapter: FixtureChapter) -> String {
    "\(folder)/chapters/\(chapter.id ?? "n\(chapter.number)").\(ReadingHash.sha256Hex(Data(chapter.text.utf8)).prefix(8)).md"
  }

  func with(_ change: (inout SiteNovel) -> Void) -> SiteNovel {
    var copy = self
    change(&copy)
    return copy
  }

  var bundleFixture: NovelFixture {
    NovelFixture(
      id: id, title: title, author: author, tags: tags, status: .ongoing, chapters: chapters, cover: nil, characters: [], scenes: [], revision: revision)
  }
}

/// A static catalog built in memory: index, one shard, the updates feed, manifests, chapter files and images, each served with an ETag.
final class UpdateSite: Sendable {
  static let firstChange: Int64 = 1_796_000_000_000

  let server = CatalogServer()
  private let state = Mutex<(changes: [UpdatesFeed.Change], published: [String: String])>(([], [:]))

  var newestChange: Int64? { state.withLock { $0.changes.map(\.atMillis).max() } }

  func entry(_ novel: SiteNovel) throws -> ShardEntry {
    ShardEntry(
      id: try ReaderStoreFixture.novel(novel.id), revision: novel.revision, status: .ongoing, title: novel.title, author: novel.author, language: "en",
      tags: novel.tags, chapters: novel.chapters.count, novel: try CatalogFixtures.path(novel.manifestPath))
  }

  func manifest(_ novel: SiteNovel) throws -> NovelManifest {
    let chapters = try novel.chapters.map { chapter in
      let data = Data(chapter.text.utf8)
      return NovelManifest.Chapter(
        id: try ReaderStoreFixture.chapter(chapter.id ?? "n\(chapter.number)"), number: chapter.number, title: chapter.title,
        words: chapter.text.split(whereSeparator: \.isWhitespace).count, sha256: try CatalogFixtures.digest(of: data), bytes: data.count,
        path: try CatalogFixtures.path(novel.chapterPath(chapter)))
    }
    let images = try novel.images.enumerated().map { index, image in
      let digest = try CatalogFixtures.digest(of: image.data)
      return NovelManifest.Image(
        id: "image-\(index)", role: CatalogImageRole(rawValue: image.role), chapter: try image.chapter.map(ReaderStoreFixture.chapter), sha256: digest,
        bytes: image.data.count, path: try CatalogFixtures.path("\(novel.folder)/images/\(digest.hex.prefix(12)).png"), file: image.file, caption: image.caption)
    }
    var bundle: NovelManifest.Bundle?
    if novel.offersBundle {
      let data = try novel.bundleFixture.data()
      bundle = NovelManifest.Bundle(path: try CatalogFixtures.path("\(novel.folder)/\(novel.revision).novel"), bytes: data.count, sha256: try CatalogFixtures.digest(of: data))
    }
    let wiki = try novel.wiki.map { text in
      let digest = try CatalogFixtures.digest(of: Data(text.utf8))
      return NovelManifest.Wiki(path: try CatalogFixtures.path("\(novel.folder)/wiki/\(digest.hex).json"), bytes: text.utf8.count, sha256: digest)
    }
    return NovelManifest(
      id: try ReaderStoreFixture.novel(novel.id), revision: novel.revision, status: .ongoing, bundle: bundle, chapters: chapters, images: images,
      gallery: novel.gallery, wiki: wiki)
  }

  /// Serves every file of `novels`, a shard to each `shardSize` of them; a novel whose revision differs from the one served before gets a change in the feed at the next instant.
  func publish(_ novels: [SiteNovel], shardSize: Int = .max) throws {
    var entries = [ShardEntry]()
    for novel in novels {
      let manifest = try manifest(novel)
      for (chapter, listed) in zip(novel.chapters, manifest.chapters) { server.serve(listed.path.text, Data(chapter.text.utf8)) }
      for (image, listed) in zip(novel.images, manifest.images) { server.serve(listed.path.text, image.data) }
      if let wiki = manifest.wiki, let text = novel.wiki { server.serve(wiki.path.text, Data(text.utf8)) }
      if let bundle = manifest.bundle { server.serve(bundle.path.text, try novel.bundleFixture.data()) }
      server.serve(novel.manifestPath, try CatalogFixtures.json(manifest), etag: "\"\(novel.revision)\"")
      entries.append(try entry(novel))
      let id = try ReaderStoreFixture.novel(novel.id)
      state.withLock { state in
        guard state.published[novel.id] != novel.revision else { return }
        state.published[novel.id] = novel.revision
        let at = (state.changes.map(\.atMillis).max() ?? Self.firstChange - 1) + 1
        state.changes.append(UpdatesFeed.Change(id: id, revision: novel.revision, chapters: novel.chapters.count, atMillis: at))
      }
    }
    let size = Swift.max(1, Swift.min(shardSize, entries.count))
    var shards = [CatalogIndex.Shard]()
    for (number, start) in stride(from: 0, to: Swift.max(entries.count, 1), by: size).enumerated() {
      let path = String(format: "shards/%04d.json", number)
      let (shard, shardData) = try CatalogFixtures.shard(path, entries: Array(entries[start..<Swift.min(start + size, entries.count)]))
      server.serve(path, shardData)
      shards.append(shard)
    }
    let feed = try CatalogFixtures.json(UpdatesFeed(changes: state.withLock { $0.changes }))
    server.serve("updates.json", feed, etag: Self.etag(feed))
    let index = try CatalogFixtures.index(shards)
    server.serve("index.json", index, etag: Self.etag(index))
  }

  /// As when the novel's changes have rolled out of the feed's window.
  func dropFromFeed(_ novel: SiteNovel) throws {
    let id = try ReaderStoreFixture.novel(novel.id)
    let changes = state.withLock { state in
      state.changes.removeAll { $0.id == id }
      return state.changes
    }
    let feed = try CatalogFixtures.json(UpdatesFeed(changes: changes))
    server.serve("updates.json", feed, etag: Self.etag(feed))
  }

  /// As when so many other novels changed since that the feed is full and no longer reaches back to the last check.
  func crowdFeed() throws {
    let newest = newestChange ?? Self.firstChange
    let changes = try (1...UpdatesFeed.capacity).map { offset in
      UpdatesFeed.Change(id: try ReaderStoreFixture.novel("other-\(offset)"), revision: "rev-1", chapters: 1, atMillis: newest + Int64(offset))
    }
    state.withLock { $0.changes = changes }
    let feed = try CatalogFixtures.json(UpdatesFeed(changes: changes))
    server.serve("updates.json", feed, etag: Self.etag(feed))
  }

  func fail(_ path: String, status: Int = 503) {
    server.serve(raw: "catalog.example.org/library/" + path, CatalogServer.Route(status: status, body: Data("down".utf8)))
  }

  func requests(to path: String) -> Int {
    server.requests(to: path).count
  }

  private static func etag(_ data: Data) -> String {
    "\"\(ReadingHash.sha256Hex(data).prefix(16))\""
  }
}
