import Foundation
import ShadowNetworking
import ShadowStore

@testable import ReaderCore

struct FixedSpace: StorageSpace {
  let bytes: Int

  func availableBytes(at directory: URL) -> Int? { bytes }
}

/// Holds a checkpoint until the test lets it go, after telling the test it was reached.
actor StageGate {
  private var waiting: CheckedContinuation<Void, Never>?
  private var isOpen = false

  func wait() async {
    guard !isOpen else { return }
    await withCheckedContinuation { waiting = $0 }
  }

  func open() {
    isOpen = true
    waiting?.resume()
    waiting = nil
  }
}

struct UpdateHarness {
  static let now = Date(timeIntervalSince1970: 1_796_600_000)

  let root: URL
  let stores: ReaderStores
  let site: UpdateSite
  let source: UUID

  var mirror: CatalogMirror { CatalogMirror(store: stores.content) }
  var reads: ContentReads { ContentReads(stores: stores) }

  static func run(at url: String = CatalogFixtures.base, _ body: (UpdateHarness) async throws -> Void) async throws {
    let root = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let stores = try ReaderStores.open(in: try ReaderVault(directory: root))
    let source = ReaderStoreFixture.source
    _ = try await LibraryWrites(stores: stores, clock: { now }, makeID: { source }).addSource(named: "Public Repository", at: try CatalogFixtures.sourceURL(url))
    try await body(UpdateHarness(root: root, stores: stores, site: UpdateSite(), source: source))
  }

  var downloads: URL { root.appending(path: "downloads", directoryHint: .isDirectory) }

  func engine(
    space: (any StorageSpace)? = nil, limits: ImportLimits = .standard, at instant: Date = now,
    through wire: (any HTTPStreamingTransport & DownloadTransport)? = nil,
    credentials: (any CatalogCredentials)? = nil,
    checkpoint: @escaping @Sendable (UpdateStage) async throws(UpdateError) -> Void = { _ async throws(UpdateError) in }
  ) -> UpdateEngine {
    UpdateEngine(
      stores: stores, mirror: mirror, directory: downloads, transport: wire ?? site.server, downloads: wire ?? site.server, credentials: credentials, space: space,
      limits: limits, clock: { instant }, pacer: ManualUptime().pacer(), checkpoint: checkpoint)
  }

  /// Imports the novel straight into the content store, as sync or a file import would, leaving the update ledger alone.
  @discardableResult
  func importDirectly(_ novel: SiteNovel, through importer: ContentImporter? = nil) async throws -> ImportOutcome {
    let chapters = try novel.chapters.map { chapter in
      let data = Data(chapter.text.utf8)
      return PackageChapter(
        number: chapter.number, title: chapter.title, sourceID: try ReaderStoreFixture.chapter(chapter.id ?? "n\(chapter.number)"), sha256: ContentDigest.of(data),
        isVerified: true, words: chapter.text.split(whereSeparator: \.isWhitespace).count, markdown: data)
    }
    let package = ReadingPackage(
      novel: try ReaderStoreFixture.novel(novel.id), revision: novel.revision, title: novel.title, author: novel.author, tags: novel.tags, chapters: chapters)
    let importer = importer ?? ContentImporter(stores: stores)
    return try await importer.apply(package, preview: try await importer.preview(package))
  }

  /// As a change that arrives by sync.
  func moveSource(to address: String) async throws {
    let url = try CatalogFixtures.sourceURL(address)
    let source = source
    _ = try await stores.main.write { transaction in try SourceRecord.edit(id: source, in: &transaction) { $0.url = url } }
  }

  func folders(of source: UUID) -> [String] {
    let folder = downloads.appending(path: source.uuidString.lowercased(), directoryHint: .isDirectory)
    return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).sorted()
  }

  /// Follows the novel from the catalog and downloads it chapter by chapter, as a first download.
  @discardableResult
  func followAndDownload(_ novel: SiteNovel, through engine: UpdateEngine? = nil) async throws -> UpdateOutcome {
    let engine = engine ?? self.engine()
    try await engine.follow(try site.entry(novel), from: source)
    let update = try await engine.update(for: try ReaderStoreFixture.novel(novel.id))
    return try await engine.apply(update)
  }

  func book(_ novel: SiteNovel) async throws -> BookRecord? {
    let id = try ReaderStoreFixture.novel(novel.id)
    return try await stores.content.read { transaction in try BookRecord.read(key: .book(id), in: transaction) }.entry?.record
  }

  func work(_ novel: SiteNovel) async throws -> WorkRecord? {
    let id = try ReaderStoreFixture.novel(novel.id)
    return try await stores.main.read { transaction in try WorkRecord.read(key: .work(id), in: transaction) }.entry?.record
  }

  func text(_ chapter: String, of novel: SiteNovel) async throws -> String {
    try await reads.markdown(of: try ReaderStoreFixture.chapter(chapter), in: try ReaderStoreFixture.novel(novel.id)).text
  }

  func listing(_ novel: SiteNovel) async throws -> ContentListing {
    try await reads.listing(of: try ReaderStoreFixture.novel(novel.id))
  }

  func pendingChanges() async throws -> (main: Int, content: Int) {
    (try await stores.main.pendingChanges(limit: Int.max).count, try await stores.content.pendingChanges(limit: Int.max).count)
  }
}
