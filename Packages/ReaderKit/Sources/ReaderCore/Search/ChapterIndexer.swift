public struct ChapterIndexer: Sendable {
  public let index: ChapterTextIndex

  public init(index: ChapterTextIndex) {
    self.index = index
  }

  /// A chapter that dropped out of the source stays readable, so it stays indexed; only removing the download or the novel drops rows.
  @discardableResult
  public func apply(outcome: ImportOutcome, reads: ContentReads) async throws(SearchIndexError) -> IndexingReport {
    var report = IndexingReport()
    var chapters = [IndexableChapter]()
    for id in outcome.stored + outcome.noLongerInSource {
      let reference = ChapterReference(novel: outcome.novel, chapter: id)
      do {
        let markdown = try await reads.markdown(of: id, in: outcome.novel)
        chapters.append(IndexableChapter(chapter: id, sha256: markdown.chapter.sha256, markdown: markdown.text))
      } catch {
        switch error {
        case .absent, .notOnDevice: report.unavailable.append(reference)
        case .corrupt: report.failed.append(reference)
        case .store, .blob:
          if Task.isCancelled { throw .cancelled }
          throw .content(error)
        }
      }
    }
    report.absorb(try await index.index(novel: outcome.novel, chapters: chapters))
    return report
  }
}
