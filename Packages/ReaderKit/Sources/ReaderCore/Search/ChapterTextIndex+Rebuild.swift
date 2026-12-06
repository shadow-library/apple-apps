import Foundation
import GRDB
import ShadowStore

extension ChapterTextIndex {
  @discardableResult
  public func rebuild(
    from reads: ContentReads, batchSize: Int = ChapterTextIndex.batchSize, progress: (@Sendable (IndexStatus) -> Void)? = nil
  ) async throws(SearchIndexError) -> IndexingReport {
    let plan = try await rebuildPlan()
    var report = IndexingReport()
    report.pruned = try await prune(plan.stale)
    report.unchanged = plan.unchanged
    var batch = [PreparedChapter]()
    var done = plan.unchanged
    for record in plan.pending {
      if Task.isCancelled { break }
      let reference = ChapterReference(novel: record.novel, chapter: record.chapter)
      let markdown: ChapterMarkdown
      do {
        markdown = try await reads.markdown(of: record.chapter, in: record.novel)
      } catch {
        switch error {
        case .absent, .notOnDevice: report.unavailable.append(reference)
        case .corrupt: report.failed.append(reference)
        case .store, .blob:
          if Task.isCancelled { throw .cancelled }
          throw .content(error)
        }
        continue
      }
      try await prepare(IndexableChapter(chapter: record.chapter, sha256: markdown.chapter.sha256, markdown: markdown.text), of: record.novel, into: &batch, report: &report)
      guard batch.count >= max(batchSize, 1) else { continue }
      let written = try await write(&batch)
      report.indexed += written
      done += written
      progress?(IndexStatus(indexedChapters: done, storedChapters: plan.total))
    }
    let written = try await write(&batch)
    report.indexed += written
    progress?(IndexStatus(indexedChapters: done + written, storedChapters: plan.total))
    if Task.isCancelled { throw .cancelled }
    return report
  }

  private struct RebuildPlan: Sendable {
    let pending: [ChapterRecord]
    let stale: [ChapterReference]
    let unchanged: Int
    let total: Int
  }

  private func rebuildPlan() async throws(SearchIndexError) -> RebuildPlan {
    do {
      return try await store.read { transaction in
        let stored = try ChapterRecord.listing(in: transaction).entries.filter { !$0.isRemoved && $0.record.blob != nil }.map(\.record).sorted {
          if $0.novel != $1.novel { return $0.novel < $1.novel }
          if $0.number != $1.number { return $0.number < $1.number }
          return $0.chapter < $1.chapter
        }
        guard try SearchTables.exist(in: transaction.database) else { return RebuildPlan(pending: stored, stale: [], unchanged: 0, total: stored.count) }
        let rows = try Row.fetchAll(transaction.database, sql: "SELECT novel, chapter, sha256, format FROM \(SearchTables.chapter)")
        var indexed = [String: Bool]()
        var references = [String: ChapterReference]()
        for row in rows {
          let novel: String = row["novel"]
          let chapter: String = row["chapter"]
          let digest: String = row["sha256"]
          let key = Self.identity(novel, chapter, digest)
          indexed[key] = row["format"] == SearchTables.formatVersion
          if let novel = NovelID(novel), let chapter = ChapterID(chapter) { references[key] = ChapterReference(novel: novel, chapter: chapter) }
        }
        var live = Set<String>()
        var pending = [ChapterRecord]()
        for record in stored {
          let key = Self.identity(record.novel.text, record.chapter.text, record.sha256.hex)
          live.insert(key)
          if indexed[key] != true { pending.append(record) }
        }
        let liveChapters = Set(stored.map { ChapterReference(novel: $0.novel, chapter: $0.chapter) })
        let stale = references.values.filter { !liveChapters.contains($0) }.sorted { ($0.novel, $0.chapter) < ($1.novel, $1.chapter) }
        return RebuildPlan(pending: pending, stale: stale, unchanged: stored.count - pending.count, total: stored.count)
      }
    } catch {
      if Task.isCancelled { throw .cancelled }
      throw .store(error)
    }
  }

  private func prune(_ stale: [ChapterReference]) async throws(SearchIndexError) -> Int {
    guard !stale.isEmpty else { return 0 }
    try await run { database in for reference in stale { try Self.delete(novel: reference.novel, chapter: reference.chapter, in: database) } }
    return stale.count
  }
}
