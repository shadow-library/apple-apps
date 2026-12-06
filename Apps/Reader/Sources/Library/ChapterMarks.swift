import Foundation
import ReaderCore

nonisolated enum ChapterReadState: Equatable {
  case read
  case current
  case unread
}

nonisolated enum ChapterChange: Equatable {
  case updated
  case noLongerInSource
}

nonisolated struct ChapterMark: Equatable, Identifiable {
  let chapter: ContentChapter
  let state: ChapterReadState
  let change: ChapterChange?

  var id: ChapterID { chapter.record.chapter }
}

/// A chapter whose revision is the book's current one, beside chapters kept from an earlier revision, came with the latest import. Whether it was new
/// or revised is not recorded: a revised chapter keeps no trace of the revision it replaced.
nonisolated enum ChapterMarks {
  static func marks(for listing: ContentListing, progress: MergedProgress?, policy: ProgressPolicy = .standard) -> [ChapterMark] {
    let chapters = listing.chapters
    let order = chapters.map(\.record.chapter)
    let current = progress?.current.position.chapter
    let furthestIndex = progress.flatMap { order.firstIndex(of: $0.furthest.chapter) }
    let furthestDone = progress.map { $0.furthest.fraction.value >= policy.endOfChapter.value } ?? false
    let latest = listing.book?.revision
    let hasEarlier = chapters.contains { $0.isInSource && $0.record.revision != latest }
    return chapters.enumerated().map { index, chapter in
      let state: ChapterReadState
      if chapter.record.chapter == current {
        state = .current
      } else if let furthestIndex, index < furthestIndex || (index == furthestIndex && furthestDone) {
        state = .read
      } else {
        state = .unread
      }
      return ChapterMark(chapter: chapter, state: state, change: change(of: chapter, latest: latest, hasEarlier: hasEarlier))
    }
  }

  private static func change(of chapter: ContentChapter, latest: String?, hasEarlier: Bool) -> ChapterChange? {
    if chapter.noLongerInSource { return .noLongerInSource }
    guard hasEarlier, let latest, chapter.record.revision == latest else { return nil }
    return .updated
  }
}
