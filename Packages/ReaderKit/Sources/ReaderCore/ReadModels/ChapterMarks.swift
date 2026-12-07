import Foundation

public enum ChapterReadState: Sendable, Equatable {
  case read
  case current
  case unread
}

public enum ChapterMarkChange: Sendable, Equatable {
  case updated
  case noLongerInSource
}

public struct ChapterMark: Sendable, Equatable, Identifiable {
  public let chapter: ContentChapter
  public let state: ChapterReadState
  public let change: ChapterMarkChange?

  public init(chapter: ContentChapter, state: ChapterReadState, change: ChapterMarkChange?) {
    self.chapter = chapter
    self.state = state
    self.change = change
  }

  public var id: ChapterID { chapter.record.chapter }
  public var bytes: Int { chapter.record.byteCount }
  public var words: Int { chapter.record.words }
}

/// Places follow the book's order; a chapter the source no longer lists has no place in it and is placed by its number. A chapter stored with the book's
/// revision beside one stored earlier came with the latest import, which stamps only the chapters it added or changed: whether one was new or revised is not
/// recorded, so both are `updated`, and an import that changed every chapter leaves nothing earlier to tell it from a first one. Downloading a novel
/// again after its download was removed stamps every chapter, so nothing is marked updated.
public enum ChapterMarks {
  public static func marks(for listing: ContentListing, progress: MergedProgress?, policy: ProgressPolicy = .standard) -> [ChapterMark] {
    let places = Places(listing)
    let current = progress?.current.position.chapter
    let furthest = progress.flatMap { places.place(of: $0.furthest.chapter) }
    let furthestDone = progress.map { $0.furthest.fraction >= policy.endOfChapter } ?? false
    let latest = listing.book?.revision
    let hasEarlier = listing.chapters.contains { $0.record.revision != latest }
    return listing.chapters.map { chapter in
      let state: ChapterReadState
      if chapter.record.chapter == current {
        state = .current
      } else if let furthest, let place = places.place(of: chapter.record.chapter), place.precedes(furthest) || (place.isSame(as: furthest) && furthestDone) {
        state = .read
      } else {
        state = .unread
      }
      return ChapterMark(chapter: chapter, state: state, change: change(of: chapter, latest: latest, hasEarlier: hasEarlier))
    }
  }

  private static func change(of chapter: ContentChapter, latest: String?, hasEarlier: Bool) -> ChapterMarkChange? {
    if chapter.noLongerInSource { return .noLongerInSource }
    guard hasEarlier, let latest, chapter.record.revision == latest else { return nil }
    return .updated
  }
}

private struct Places {
  /// Compared by book order when both are listed and by number otherwise, which is no total order, so places are never sorted.
  struct Place {
    let index: Int?
    let number: Int

    func precedes(_ other: Place) -> Bool {
      if let index, let otherIndex = other.index { return index < otherIndex }
      return number < other.number
    }

    func isSame(as other: Place) -> Bool {
      if let index, let otherIndex = other.index { return index == otherIndex }
      return index == nil && other.index == nil && number == other.number
    }
  }

  private let places: [ChapterID: Place]

  init(_ listing: ContentListing) {
    let order = Dictionary(zip(listing.book?.chapters ?? [], 0...)) { first, _ in first }
    places = Dictionary(listing.chapters.map { ($0.record.chapter, Place(index: order[$0.record.chapter], number: $0.record.number)) }) { first, _ in first }
  }

  func place(of chapter: ChapterID) -> Place? { places[chapter] }
}
