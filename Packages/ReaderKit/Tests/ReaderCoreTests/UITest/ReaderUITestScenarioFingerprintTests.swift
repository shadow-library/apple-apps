import Foundation
import ShadowStore
import Testing

@testable import ReaderCore

/// `READER_UITEST_SCENARIOS_RECORD=1 swift test --package-path Packages/ReaderKit --filter ReaderUITestScenarioFingerprintTests` rewrites the
/// fingerprints; every other run only compares.
@Suite("Reader UI test scenario fingerprints", TestTimeLimit.standard)
struct ReaderUITestScenarioFingerprintTests {
  @Test("should seed the same content twice, whatever the store's clock reads, and match its recorded fingerprint", arguments: ReaderUITestScenario.allCases)
  func shouldMatchTheRecordedFingerprint(scenario: ReaderUITestScenario) async throws {
    let first = try await SeededLibrary.seed(scenario)
    defer { first.tearDown() }
    let second = try await SeededLibrary.seed(scenario, storeClock: ReaderUITestScenario.seededAt.addingTimeInterval(3 * 86_400 + 1.5))
    defer { second.tearDown() }
    let lines = try await ReaderScenarioFingerprint.lines(of: first.stores)

    #expect(try await ReaderScenarioFingerprint.lines(of: second.stores) == lines)
    let digest = try await ReaderScenarioFingerprint.sha256(of: first.stores)
    let url = ReaderScenarioFingerprint.fixtureURL(of: scenario)
    if ReaderScenarioFingerprint.isRecording {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("\(digest)\n".utf8).write(to: url, options: .atomic)
      return
    }
    let recorded = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(
      recorded == digest,
      """
      The \(scenario.rawValue) scenario no longer seeds the content Fixtures/uitest-scenarios/\(scenario.rawValue).sha256 records. If the change is meant, \
      rerun with \(ReaderScenarioFingerprint.recordVariable)=1 and commit the new fingerprint.
      """)
  }

  @Test("should fingerprint a change to any seeded value")
  func shouldFingerprintAChange() async throws {
    let seeded = try await SeededLibrary.seed(.library)
    defer { seeded.tearDown() }
    let before = try await ReaderScenarioFingerprint.sha256(of: seeded.stores)
    let novel = try ReaderUITestNovels.harborLights.package().novel

    try await LibraryWrites(stores: seeded.stores, clock: { ReaderUITestScenario.seededAt }).setRating(4, of: novel)

    #expect(try await ReaderScenarioFingerprint.sha256(of: seeded.stores) != before)
  }

  @Test("should seed two downloaded novels for the library scenario")
  func shouldSeedTheLibrary() async throws {
    let seeded = try await SeededLibrary.seed(.library)
    defer { seeded.tearDown() }
    let books = try await seeded.stores.content.read { transaction in try BookRecord.listing(in: transaction).entries.filter { !$0.isRemoved } }

    #expect(books.map(\.record.novel.text).sorted() == ["harbor-lights", "the-glass-stair"])
  }

  @Test("should seed a downloaded novel whose catalog now offers a new chapter, and download it from the stub")
  func shouldSeedAnAvailableUpdate() async throws {
    let seeded = try await SeededLibrary.seed(.updateAvailable)
    defer { seeded.tearDown() }
    let engine = UpdateEngine(
      stores: seeded.stores, mirror: CatalogMirror(store: seeded.stores.content), directory: seeded.downloads, transport: ReaderUITestCatalogSite.shared,
      downloads: ReaderUITestCatalogSite.shared)

    let report = try await engine.check()
    #expect(report.failures.isEmpty)
    let update = try #require(report.available.first)
    #expect(update.novel.text == "the-glass-stair")
    #expect(update.newChapters.count == 1)
    _ = try await engine.apply(update) { _ in }
    let chapters = try await ContentReads(stores: seeded.stores).listing(of: update.novel).chapters
    #expect(chapters.map(\.record.chapter.text) == ["c1", "c2", "c3"])
  }

  @Test("should answer where the library lives in every scenario but the welcome")
  func shouldAnswerTheLocation() {
    for scenario in ReaderUITestScenario.allCases {
      #expect(scenario.answersLocation == (scenario != .welcome))
    }
  }
}

struct SeededLibrary {
  let root: URL
  let stores: ReaderStores

  var downloads: URL { root.appending(path: "Downloads", directoryHint: .isDirectory) }

  static func seed(_ scenario: ReaderUITestScenario, storeClock: Date = ReaderUITestScenario.seededAt) async throws -> SeededLibrary {
    let root = try ReaderStoreFixture.temporaryDirectory()
    let stores = try ReaderStores.open(in: try ReaderVault(directory: root), wallClock: { storeClock })
    let seeded = SeededLibrary(root: root, stores: stores)
    try await ReaderUITestSeed(stores: stores, downloads: seeded.downloads).seed(scenario)
    return seeded
  }

  func tearDown() {
    try? FileManager.default.removeItem(at: root)
  }
}
