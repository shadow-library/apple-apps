import ShadowReading
import ShadowStore

enum AnchorSurvey {
  /// Measures every live reading place and bookmark in a revised chapter against its new text, the way the reader relocates it on opening.
  static func survey(_ novel: NovelID, revised: Set<ChapterID>, in stores: ReaderStores) async -> AnchorReport {
    guard !revised.isEmpty else { return AnchorReport() }
    let anchors: [ReadingAnchor]
    do {
      anchors = try await stores.main.read { transaction in
        let places = try ReadingProgressRecord.listing(of: novel, in: transaction).entries.filter { !$0.isRemoved }.map { ReadingAnchor(position: $0.record.position) }
        let marks = try BookmarkRecord.listing(in: transaction).entries.filter { !$0.isRemoved && $0.record.novel == novel }.map { entry in
          ReadingAnchor(chapter: entry.record.chapter, fraction: .start, paragraphIndex: entry.record.paragraphIndex, paragraphHash: entry.record.paragraphHash)
        }
        return (places + marks).filter { revised.contains($0.chapter) }
      }
    } catch {
      return AnchorReport()
    }
    let reads = ContentReads(stores: stores)
    var documents = [ChapterID: ChapterDocument?]()
    var report = AnchorReport()
    for anchor in anchors {
      if documents[anchor.chapter] == nil {
        let text = try? await reads.markdown(of: anchor.chapter, in: novel).text
        documents[anchor.chapter] = .some(text.flatMap { try? MarkdownParser().chapter($0) })
      }
      guard let document = documents[anchor.chapter] ?? nil else {
        report.approximate += 1
        continue
      }
      switch anchor.relocate(in: document).quality {
      case .exact: report.exact += 1
      case .movedByHash: report.moved += 1
      case .approximateByFraction: report.approximate += 1
      }
    }
    return report
  }
}
