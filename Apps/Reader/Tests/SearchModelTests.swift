import Foundation
import ReaderCore
import ShadowAppShell
import Synchronization
import Testing

@testable import Reader

nonisolated final class RecordingLibrarySearch: LibrarySearching {
  private let searches = Mutex<[String]>([])
  let real: LibrarySearch?
  let failure: SearchIndexError?

  init(real: LibrarySearch? = nil, failure: SearchIndexError? = nil) {
    self.real = real
    self.failure = failure
  }

  var texts: [String] { searches.withLock { $0 } }

  func search(_ text: String, scope: SearchScope, limit: Int) async throws(SearchIndexError) -> SearchResults {
    searches.withLock { $0.append(text) }
    if let failure { throw failure }
    guard let real else { throw .cancelled }
    return try await real.search(text, scope: scope, limit: limit)
  }
}

nonisolated final class ScriptedIndex: SearchIndexing {
  private let rebuilds = Mutex(0)
  let real: ChapterTextIndexing
  let holds: Bool

  init(stores: ReaderStores, holds: Bool = false) {
    real = ChapterTextIndexing(index: ChapterTextIndex(stores: stores), reads: ContentReads(stores: stores))
    self.holds = holds
  }

  var rebuildCount: Int { rebuilds.withLock { $0 } }

  func status() async throws(SearchIndexError) -> IndexStatus { try await real.status() }

  func rebuild(progress: @escaping @Sendable (IndexStatus) -> Void) async throws(SearchIndexError) -> IndexingReport {
    rebuilds.withLock { $0 += 1 }
    guard holds else { return try await real.rebuild(progress: progress) }
    progress(try await real.status())
    while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
    throw .cancelled
  }
}

@Suite("SearchModel", TestTimeLimit.standard)
@MainActor
struct SearchModelTests {
  private func model(_ library: any LibrarySearching, index: (any SearchIndexing)? = nil, harness: LibraryHarness) -> SearchModel {
    SearchModel(
      context: SearchContext(
        library: library, index: index ?? ScriptedIndex(stores: harness.stores), catalogs: nil, recent: RecentSearches(defaults: harness.defaults)))
  }

  @Test("should search only the text standing when the typing pauses")
  func shouldDebounce() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    try await harness.add(try LibraryHarness.package(chapters: [FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "It rained on the stair.")]))
    _ = try await ChapterTextIndex(stores: harness.stores).rebuild(from: harness.content)
    let library = RecordingLibrarySearch(real: LibrarySearch(stores: harness.stores))
    let model = model(library, harness: harness)

    var running: Task<Void, Never>?
    for text in ["r", "ra", "rai", "rained"] {
      running?.cancel()
      model.text = text
      running = Task { await model.run() }
    }
    await running?.value

    #expect(library.texts == ["rained"])
    let results = try #require(model.results?.value ?? nil)
    #expect(results.groups.map(\.title) == ["The Glass Stair"])
    #expect(results.groups.first?.passages.first?.snippet.text.contains("rained") == true)
  }

  @Test("should never show a cancelled search as a failure")
  func shouldIgnoreCancellation() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = model(RecordingLibrarySearch(failure: .cancelled), harness: harness)
    model.text = "rain"
    await model.run()
    #expect(model.results == .loading)

    let stopped = Task { await model.run() }
    stopped.cancel()
    await stopped.value
    #expect(model.results == .loading)
  }

  @Test("should show a real failure by its code, and a query with no words as no results")
  func shouldShowFailures() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let failing = model(RecordingLibrarySearch(failure: .digestMismatch(try CatalogFixture.chapter("c1"))), harness: harness)
    failing.text = "rain"
    await failing.run()
    guard case .some(.failed(let error)) = failing.results else {
      Issue.record("expected a failure, found \(String(describing: failing.results))")
      return
    }
    #expect(error.detail == "reader_search.digest_mismatch")

    let empty = model(RecordingLibrarySearch(real: LibrarySearch(stores: harness.stores)), harness: harness)
    empty.text = "?!"
    await empty.run()
    #expect(empty.results?.value??.groups.isEmpty == true)

    empty.text = "  "
    await empty.run()
    #expect(empty.results == nil)
  }

  @Test("should rebuild the index with progress and read its status again")
  func shouldRebuild() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    try await harness.add(try LibraryHarness.package())
    let index = ScriptedIndex(stores: harness.stores)
    let model = model(RecordingLibrarySearch(), index: index, harness: harness)
    await model.loadStatus()
    #expect(model.indexStatus?.indexedChapters == 0)
    #expect(model.indexStatus?.storedChapters == 2)

    model.startRebuild()
    model.startRebuild()
    await model.settle()
    #expect(index.rebuildCount == 1)
    #expect(model.indexStatus?.indexedChapters == 2)
    #expect(model.indexStatus?.isComplete == true)
    #expect(model.rebuilding == nil)
    #expect(!model.isRebuilding)
    #expect(model.rebuildFailure == nil)
  }

  @Test("should stop a rebuild without reporting it as a failure")
  func shouldCancelARebuild() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    try await harness.add(try LibraryHarness.package())
    let model = model(RecordingLibrarySearch(), index: ScriptedIndex(stores: harness.stores, holds: true), harness: harness)
    model.startRebuild()
    try await LibraryHarness.eventually { model.rebuilding != nil }
    #expect(model.rebuilding?.storedChapters == 2)
    model.cancelRebuild()
    await model.settle()
    #expect(model.rebuildFailure == nil)
    #expect(!model.isRebuilding)
  }
}

@Suite("RecentSearches", TestTimeLimit.quick)
@MainActor
struct RecentSearchesTests {
  @Test("should keep the newest ten searches once each, on this device")
  func shouldCapAndDeduplicate() throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let recent = RecentSearches(defaults: harness.defaults)
    for index in 1...12 { recent.add("query \(index)") }
    #expect(recent.load().count == RecentSearches.limit)
    #expect(recent.load().first == "query 12")
    #expect(recent.load().last == "query 3")

    recent.add("  QUERY 5 ")
    #expect(recent.load().first == "QUERY 5")
    #expect(recent.load().filter { $0.lowercased() == "query 5" }.count == 1)
    #expect(recent.load().count == RecentSearches.limit)

    recent.add("   ")
    #expect(recent.load().first == "QUERY 5")

    recent.clear()
    #expect(recent.load().isEmpty)
    #expect(harness.defaults.object(forKey: RecentSearches.key) == nil)
  }
}

@Suite("SnippetText", TestTimeLimit.quick)
struct SnippetTextTests {
  @Test("should mark the matches and survive ranges outside the text")
  func shouldHighlight() {
    let text = SnippetText.highlighted("It rained 🌧 again", matches: [3..<9, 50..<60, 4..<6, 10..<12], truncatedAtStart: true)
    #expect(String(text.characters) == "…It rained 🌧 again")
    let marked = text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(text[$0.range].characters) }
    #expect(marked == ["rained", "🌧"])
  }
}
