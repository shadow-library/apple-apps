import Foundation
import GRDB
import ShadowStore
import ShadowSync
import Testing

@testable import ReaderCore

struct SearchHarness {
  let harness: ImportHarness

  var index: ChapterTextIndex { ChapterTextIndex(stores: harness.stores) }
  var search: LibrarySearch { LibrarySearch(stores: harness.stores) }

  static func with(_ body: (SearchHarness) async throws -> Void) async throws {
    try await ImportHarness.withStores { harness in try await body(SearchHarness(harness: harness)) }
  }

  @discardableResult
  func add(_ fixture: NovelFixture) async throws -> ImportOutcome {
    let outcome = try await harness.add(fixture).outcome
    try await ChapterIndexer(index: index).apply(outcome: outcome, reads: harness.reads)
    return outcome
  }

  func rows() async throws -> [String] {
    try await harness.stores.content.read { transaction in
      guard try SearchTables.exist(in: transaction.database) else { return [] }
      let rows = try GRDB.Row.fetchAll(
        transaction.database, sql: "SELECT novel, chapter, position, hash, text FROM \(SearchTables.paragraph) ORDER BY novel, chapter, position")
      return rows.map { "\($0["novel"] as String)/\($0["chapter"] as String)/\($0["position"] as Int)/\($0["hash"] as String)/\($0["text"] as String)" }
    }
  }

  func chapterRows() async throws -> [String] {
    try await harness.stores.content.read { transaction in
      guard try SearchTables.exist(in: transaction.database) else { return [] }
      let rows = try GRDB.Row.fetchAll(transaction.database, sql: "SELECT novel, chapter, sha256, paragraphs FROM \(SearchTables.chapter) ORDER BY novel, chapter")
      return rows.map { "\($0["novel"] as String)/\($0["chapter"] as String)/\($0["sha256"] as String)/\($0["paragraphs"] as Int)" }
    }
  }

  func ftsMatches(_ expression: String) async throws -> Int {
    try await harness.stores.content.read { transaction in
      try Int.fetchOne(transaction.database, sql: "SELECT COUNT(*) FROM \(SearchTables.text) WHERE \(SearchTables.text) MATCH ?", arguments: [expression]) ?? 0
    }
  }
}

extension NovelFixture {
  static func searchable(id: String = "salt-and-static-3f1c", title: String = "Salt & Static", author: String? = "Ines Okafor", _ texts: [String]) -> NovelFixture {
    NovelFixture().with {
      $0.id = id
      $0.title = title
      $0.author = author
      $0.chapters = texts.enumerated().map { .numbered($0.offset + 1, $0.element) }
      $0.cover = nil
      $0.characters = []
      $0.scenes = []
    }
  }
}

func indexable(_ chapter: String, _ markdown: String) throws -> IndexableChapter {
  IndexableChapter(chapter: try ReaderStoreFixture.chapter(chapter), sha256: ContentDigest.of(Data(markdown.utf8)), markdown: markdown)
}

func expectCancelled<Value: Sendable>(_ body: () async throws -> Value) async {
  do {
    _ = try await body()
    Issue.record("the call finished without being cancelled")
  } catch {
    #expect((error as? SearchIndexError)?.code == SearchIndexError.cancelled.code)
  }
}
