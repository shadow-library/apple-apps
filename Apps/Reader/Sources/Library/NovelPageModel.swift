import Foundation
import Observation
import ReaderCore
import ShadowAppShell

enum NovelSection: String, CaseIterable, Identifiable {
  case chapters
  case details
  case gallery
  case notes

  var id: Self { self }
}

nonisolated struct NovelContent: Equatable {
  let listing: ContentListing
  let bytes: Int
}

nonisolated enum NovelResume: Equatable {
  case resume(ReadingAnchor)
  case start(ChapterID?)

  init(item: LibraryItem, content: NovelContent?) {
    if let progress = item.progress {
      self = .resume(progress.currentAnchor)
    } else {
      self = .start(content?.listing.chapters.first?.record.chapter)
    }
  }

  var anchor: ReadingAnchor? {
    switch self {
    case .resume(let anchor): anchor
    case .start(let chapter): chapter.map { ReadingAnchor(chapter: $0, fraction: .start, paragraphIndex: 0, paragraphHash: nil) }
    }
  }
}

nonisolated struct ContentKey: Hashable {
  let novel: NovelID
  let revision: String?
  let isOnDevice: Bool
}

@Observable
final class NovelPageModel {
  let novel: NovelID
  var section = NovelSection.chapters
  var failure: PresentedError?
  let detail = ReadObserver<NovelDetail?>()
  let shelves = ReadObserver<ShelfList>()
  private(set) var content = Loadable<NovelContent?>.loading
  private(set) var offers: [ContentOffer] = []
  private(set) var fetching: ContentOffer?
  @ObservationIgnored let context: LibraryContext

  init(novel: NovelID, context: LibraryContext) {
    self.novel = novel
    self.context = context
  }

  var item: LibraryItem? { detail.state.value??.item }

  var isMissing: Bool {
    guard case .loaded(let detail) = detail.state else { return false }
    return detail == nil
  }

  var marks: [ChapterMark] {
    guard let listing = content.value??.listing else { return [] }
    return ChapterMarks.marks(for: listing, progress: item?.progress)
  }

  var resume: NovelResume? { item.map { NovelResume(item: $0, content: content.value ?? nil) } }

  var contentKey: ContentKey? {
    item.map { ContentKey(novel: novel, revision: $0.work.revision, isOnDevice: $0.isOnDevice) }
  }

  func observe() async {
    let (reads, novel) = (context.library.reads, novel)
    async let detail: Void = detail.run { reads.observeDetail(of: novel) }
    async let shelves: Void = shelves.run { reads.observeShelves() }
    _ = await (detail, shelves)
  }

  func loadContent() async {
    guard let item else { return }
    guard item.isOnDevice else {
      content = .loaded(nil)
      offers = await context.fetcher.offers(for: novel)
      return
    }
    do {
      let listing = try await context.content.listing(of: novel)
      let bytes = try await context.content.storageSize(of: novel)
      content = .loaded(NovelContent(listing: listing, bytes: bytes))
    } catch {
      content = .failed(LibraryErrors.presented(error))
    }
  }

  func anchor(for mark: ChapterMark) -> ReadingAnchor {
    if mark.state == .current, let progress = item?.progress, progress.currentAnchor.chapter == mark.id { return progress.currentAnchor }
    return ReadingAnchor(chapter: mark.id, fraction: .start, paragraphIndex: 0, paragraphHash: nil)
  }

  func setStatus(_ status: LibraryStatus) async {
    await perform { try await self.context.library.writes.setStatus(status, of: self.novel) }
  }

  func setRating(_ rating: Int?) async {
    await perform { try await self.context.library.writes.setRating(rating, of: self.novel) }
  }

  func setFollowed(_ followed: Bool) async {
    await perform { try await self.context.library.writes.follow(self.novel, followed) }
  }

  func toggle(_ shelf: UUID) async {
    guard let item else { return }
    if item.shelves.contains(shelf) {
      await perform { try await self.context.library.writes.remove(self.novel, fromShelf: shelf) }
    } else {
      await perform { try await self.context.library.writes.add(self.novel, toShelf: shelf) }
    }
  }

  func removeBookmark(_ bookmark: BookmarkRecord) async {
    await perform { try await self.context.library.writes.removeBookmark(bookmark.id) }
  }

  func fetch(_ offer: ContentOffer) async {
    guard fetching == nil else { return }
    fetching = offer
    defer { fetching = nil }
    await perform { try await self.context.fetcher.fetch(offer, for: self.novel) }
  }

  func dismissFailure() { failure = nil }

  private func perform(_ work: @escaping () async throws -> Void) async {
    do {
      try await work()
    } catch {
      failure = LibraryErrors.presented(error)
    }
  }
}
