import CryptoKit
import Foundation
import ReaderCore
import ShadowStore

@testable import Reader

struct LibraryFixtureError: Error {}

struct FixtureChapter {
  let id: String
  let number: Int
  let title: String
  let text: String
}

nonisolated struct FixedPresence: ContentPresence {
  let novels: Set<NovelID>

  func novelsOnDevice() async throws -> Set<NovelID> { novels }
}

nonisolated struct FailingDownloads: DownloadRemoving {
  func remove(_ novel: NovelID) async throws { throw ContentWriteError.invalidPackage("test") }

  func releaseUnused() async throws -> SpaceRelease { .postponed }
}

nonisolated struct FixedOffers: ContentFetcher {
  let offers: [ContentOffer]

  func offers(for novel: NovelID) async -> [ContentOffer] { offers }

  func fetch(_ offer: ContentOffer, for novel: NovelID) async throws {}
}

actor RecordingSearchIndex: SearchIndexMaintenance {
  private(set) var removed: [NovelID] = []
  private(set) var clears = 0

  func size() async throws -> Int { 4096 }

  func clear() async throws { clears += 1 }

  func removeNovel(_ novel: NovelID) async throws { removed.append(novel) }
}

nonisolated struct PackageImporter: NovelImporting {
  let importer: ContentImporter
  let result: @Sendable () throws -> ReadingPackage

  func read(_ url: URL) async throws -> ReadingPackage { try result() }

  func preview(_ package: ReadingPackage) async throws(ContentWriteError) -> ImportPreview { try await importer.preview(package) }

  func apply(_ package: ReadingPackage, preview: ImportPreview) async throws(ContentWriteError) -> ImportOutcome {
    try await importer.apply(package, preview: preview)
  }
}

actor ReadGate {
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private var isOpen = false
  private(set) var arrivals = 0

  func pass() async {
    arrivals += 1
    guard !isOpen else { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  func open() {
    isOpen = true
    for waiter in waiters { waiter.resume() }
    waiters.removeAll()
  }
}

nonisolated struct GatedImporter: NovelImporting {
  let importer: ContentImporter
  let gate: ReadGate
  let packages: [String: ReadingPackage]

  func read(_ url: URL) async throws -> ReadingPackage {
    await gate.pass()
    guard let package = packages[url.lastPathComponent] else { throw ImportFileError.unavailable }
    return package
  }

  func preview(_ package: ReadingPackage) async throws(ContentWriteError) -> ImportPreview { try await importer.preview(package) }

  func apply(_ package: ReadingPackage, preview: ImportPreview) async throws(ContentWriteError) -> ImportOutcome {
    try await importer.apply(package, preview: preview)
  }
}

actor RecordingSideEffects: ImportSideEffects {
  private(set) var outcomes: [NovelID] = []

  func didImport(_ outcome: ImportOutcome) async { outcomes.append(outcome.novel) }
}

@MainActor
final class LibraryHarness {
  let root: URL
  let stores: ReaderStores
  let defaults: UserDefaults
  private let suiteName: String

  init() throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent("reader-library-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    stores = try ReaderStores.open(in: try ReaderVault(directory: root))
    suiteName = "com.shadow.apps.reader.tests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suiteName) else { throw LibraryFixtureError() }
    self.defaults = defaults
  }

  func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    try? stores.main.close()
    try? stores.content.close()
    try? FileManager.default.removeItem(at: root)
  }

  var content: ContentReads { ContentReads(stores: stores) }

  func library(onDevice: Set<NovelID> = []) -> ReaderLibrary {
    ReaderLibrary(
      stores: stores, device: DeviceID(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000A") ?? UUID(), name: "Test"), clock: { Date(timeIntervalSince1970: 1_800_000_000) },
      presence: FixedPresence(novels: onDevice))
  }

  func context(
    onDevice: Set<NovelID> = [], fetcher: any ContentFetcher = NoContentFetcher(), searchIndex: any SearchIndexMaintenance = NoSearchIndex(),
    downloads: (any DownloadRemoving)? = nil
  ) -> LibraryContext {
    LibraryContext(
      library: library(onDevice: onDevice), content: content, downloads: downloads ?? DownloadRemover(stores: stores, searchIndex: searchIndex), searchIndex: searchIndex,
      fetcher: fetcher,
      importer: NovelImportModel(importer: ReaderNovelImporter(stores: stores)), preferences: LibraryPreferences(defaults: defaults), covers: nil)
  }

  @discardableResult
  func add(_ package: ReadingPackage) async throws -> ImportOutcome {
    let importer = ContentImporter(stores: stores)
    return try await importer.apply(package, preview: try await importer.preview(package))
  }

  static func novel(_ text: String) throws -> NovelID {
    guard let novel = NovelID(text) else { throw LibraryFixtureError() }
    return novel
  }

  static func package(
    novel: String = "glass-stair", revision: String = "r1", title: String = "The Glass Stair", author: String? = "Ada Vale", tags: [String] = ["mystery"],
    chapters: [FixtureChapter] = [
      FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "It rained."), FixtureChapter(id: "c2", number: 2, title: "The Stair", text: "She climbed."),
    ]
  ) throws -> ReadingPackage {
    ReadingPackage(
      novel: try Self.novel(novel), revision: revision, title: title, author: author, tags: tags,
      chapters: try chapters.map { chapter in
        let data = Data(chapter.text.utf8)
        let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard let digest = ContentDigest(hex) else { throw LibraryFixtureError() }
        return PackageChapter(
          number: chapter.number, title: chapter.title, sourceID: ChapterID(chapter.id), sha256: digest, isVerified: true, words: 2, markdown: data)
      })
  }

  static func eventually(_ condition: () -> Bool) async throws {
    for _ in 0..<400 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    throw LibraryFixtureError()
  }
}
