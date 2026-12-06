import Foundation
import GRDB
import ShadowStore

/// Lives in the content store's file beside its chapters, never syncs, and can always be rebuilt from the stored chapter blobs.
public struct ChapterTextIndex: Sendable {
  public static let batchSize = 16

  public let store: VaultStore
  private let now: @Sendable () -> Date
  private let checkpoint: @Sendable () -> Void

  public init(stores: ReaderStores, now: @escaping @Sendable () -> Date = { Date() }) {
    self.init(stores: stores, now: now, checkpoint: {})
  }

  init(stores: ReaderStores, now: @escaping @Sendable () -> Date, checkpoint: @escaping @Sendable () -> Void) {
    self.store = stores.content
    self.now = now
    self.checkpoint = checkpoint
  }

  @discardableResult
  public func index(novel: NovelID, chapters: [IndexableChapter]) async throws(SearchIndexError) -> IndexingReport {
    let current = try await indexedDigests(of: novel)
    var report = IndexingReport()
    var batch = [PreparedChapter]()
    for chapter in chapters {
      if Task.isCancelled { break }
      if current[chapter.chapter] == chapter.sha256 {
        report.unchanged += 1
        continue
      }
      try await prepare(chapter, of: novel, into: &batch, report: &report)
      if batch.count >= Self.batchSize { report.indexed += try await write(&batch) }
    }
    report.indexed += try await write(&batch)
    if Task.isCancelled { throw .cancelled }
    return report
  }

  @discardableResult
  public func replaceChapter(novel: NovelID, chapter: IndexableChapter) async throws(SearchIndexError) -> Bool {
    guard let prepared = try ParagraphTexts.prepare(chapter, of: novel) else {
      try await removeChapters(novel: novel, ids: [chapter.chapter])
      return false
    }
    var batch = [prepared]
    return try await write(&batch) == 1
  }

  public func removeChapters(novel: NovelID, ids: [ChapterID]) async throws(SearchIndexError) {
    guard !ids.isEmpty else { return }
    try await run { database in
      guard try SearchTables.exist(in: database) else { return }
      for id in ids { try Self.delete(novel: novel, chapter: id, in: database) }
    }
  }

  public func removeNovel(_ novel: NovelID) async throws(SearchIndexError) {
    try await run { database in
      guard try SearchTables.exist(in: database) else { return }
      try database.execute(sql: "DELETE FROM \(SearchTables.paragraph) WHERE novel = ?", arguments: [novel.text])
      try database.execute(sql: "DELETE FROM \(SearchTables.chapter) WHERE novel = ?", arguments: [novel.text])
    }
  }

  public func clear() async throws(SearchIndexError) {
    try await run { database in try SearchTables.drop(in: database) }
  }

  public func searchIndexSize() async throws(SearchIndexError) -> Int {
    try await run { database in
      guard try SearchTables.exist(in: database) else { return 0 }
      var total =
        try Int.fetchOne(
          database, sql: "SELECT COALESCE(SUM(LENGTH(text) + LENGTH(hash) + LENGTH(novel) + LENGTH(chapter) + 24), 0) FROM \(SearchTables.paragraph)") ?? 0
      total += try Int.fetchOne(database, sql: "SELECT COALESCE(SUM(LENGTH(sha256) + LENGTH(novel) + LENGTH(chapter) + 24), 0) FROM \(SearchTables.chapter)") ?? 0
      for (shadow, column) in SearchTables.shadowSizes where try database.tableExists(shadow) {
        total += try Int.fetchOne(database, sql: "SELECT COALESCE(SUM(LENGTH(\(column))), 0) FROM \(shadow)") ?? 0
      }
      return total
    }
  }

  public func status(of novel: NovelID? = nil) async throws(SearchIndexError) -> IndexStatus {
    do {
      return try await store.read { transaction in
        let stored = try ChapterRecord.listing(in: transaction).entries.filter { !$0.isRemoved && $0.record.blob != nil && (novel == nil || $0.record.novel == novel) }
        guard try SearchTables.exist(in: transaction.database) else { return IndexStatus(indexedChapters: 0, storedChapters: stored.count) }
        let rows = try Row.fetchAll(transaction.database, sql: "SELECT novel, chapter, sha256, format FROM \(SearchTables.chapter)")
        var current = Set<String>()
        for row in rows where row["format"] == SearchTables.formatVersion { current.insert(Self.identity(row["novel"], row["chapter"], row["sha256"])) }
        let indexed = stored.filter { current.contains(Self.identity($0.record.novel.text, $0.record.chapter.text, $0.record.sha256.hex)) }.count
        return IndexStatus(indexedChapters: indexed, storedChapters: stored.count)
      }
    } catch {
      if Task.isCancelled { throw .cancelled }
      throw .store(error)
    }
  }

  func indexedDigests(of novel: NovelID) async throws(SearchIndexError) -> [ChapterID: ContentDigest] {
    do {
      return try await store.read { transaction in
        guard try SearchTables.exist(in: transaction.database) else { return [:] }
        let rows = try Row.fetchAll(
          transaction.database, sql: "SELECT chapter, sha256 FROM \(SearchTables.chapter) WHERE novel = ? AND format = ?", arguments: [novel.text, SearchTables.formatVersion])
        var digests = [ChapterID: ContentDigest]()
        for row in rows {
          let chapter: String = row["chapter"]
          let digest: String = row["sha256"]
          if let chapter = ChapterID(chapter), let digest = ContentDigest(digest) { digests[chapter] = digest }
        }
        return digests
      }
    } catch {
      if Task.isCancelled { throw .cancelled }
      throw .store(error)
    }
  }

  func prepare(_ chapter: IndexableChapter, of novel: NovelID, into batch: inout [PreparedChapter], report: inout IndexingReport) async throws(SearchIndexError) {
    do {
      if let prepared = try ParagraphTexts.prepare(chapter, of: novel) {
        batch.append(prepared)
      } else {
        report.failed.append(ChapterReference(novel: novel, chapter: chapter.chapter))
      }
    } catch {
      switch error {
      case .digestMismatch, .paragraphMismatch: report.failed.append(ChapterReference(novel: novel, chapter: chapter.chapter))
      default: throw error
      }
    }
    checkpoint()
    await Task.yield()
  }

  func write(_ batch: inout [PreparedChapter]) async throws(SearchIndexError) -> Int {
    guard !batch.isEmpty else { return 0 }
    let chapters = batch
    let indexedAt = SearchTables.milliseconds(now())
    batch = []
    try await run { database in
      try SearchTables.dropIfFormatDiffers(in: database)
      try SearchTables.create(in: database)
      let insert = try database.cachedStatement(sql: "INSERT INTO \(SearchTables.paragraph) (novel, chapter, position, hash, text) VALUES (?, ?, ?, ?, ?)")
      for chapter in chapters {
        try Self.delete(novel: chapter.novel, chapter: chapter.chapter, in: database)
        for paragraph in chapter.paragraphs {
          try insert.execute(arguments: [chapter.novel.text, chapter.chapter.text, paragraph.identity.index, paragraph.identity.hash.hex, paragraph.text])
        }
        try database.execute(
          sql: "INSERT INTO \(SearchTables.chapter) (novel, chapter, sha256, format, paragraphs, indexed_at) VALUES (?, ?, ?, ?, ?, ?)",
          arguments: [chapter.novel.text, chapter.chapter.text, chapter.sha256.hex, SearchTables.formatVersion, chapter.paragraphs.count, indexedAt])
      }
    }
    return chapters.count
  }

  func run<T: Sendable>(_ body: @escaping @Sendable (Database) throws -> T) async throws(SearchIndexError) -> T {
    let store = store
    let attempt = { () async throws(StoreError) -> T in try await store.write { transaction in try body(transaction.database) } }
    let shielded = Task.detached { () async -> Result<T, StoreError> in
      do throws(StoreError) {
        return .success(try await attempt())
      } catch {
        return .failure(error)
      }
    }
    switch await shielded.value {
    case .success(let value): return value
    case .failure(let error): throw .store(error)
    }
  }

  static func delete(novel: NovelID, chapter: ChapterID, in database: Database) throws {
    try database.execute(sql: "DELETE FROM \(SearchTables.paragraph) WHERE novel = ? AND chapter = ?", arguments: [novel.text, chapter.text])
    try database.execute(sql: "DELETE FROM \(SearchTables.chapter) WHERE novel = ? AND chapter = ?", arguments: [novel.text, chapter.text])
  }

  static func identity(_ novel: String, _ chapter: String, _ digest: String) -> String {
    "\(novel)/\(chapter)/\(digest)"
  }
}
