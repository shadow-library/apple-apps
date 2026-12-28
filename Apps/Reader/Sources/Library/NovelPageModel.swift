import Foundation
import Observation
import ReaderCore
import ShadowAppShell

enum NovelSection: String, CaseIterable, Identifiable {
  case chapters
  case details
  case gallery
  case wiki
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
  var showsLaterPictures = false
  var removing: LibraryItem?
  var removingDownload: LibraryItem?
  let detail = ReadObserver<NovelDetail?>()
  let shelves = ReadObserver<ShelfList>()
  let chapters = ReadObserver<NovelChapters>()
  private(set) var loadedOffers: [ContentOffer]?
  private(set) var fetching: ContentOffer?
  private(set) var genres: [NovelGenre] = []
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

  /// What the presence says decides whether the novel is a ghost; the chapters read decides what is stored.
  var content: Loadable<NovelContent?> {
    guard let item else { return .loading }
    guard item.isOnDevice else { return .loaded(nil) }
    return chapters.state.map { NovelContent(listing: $0.listing, bytes: $0.bytesOnDevice) }
  }

  var marks: [ChapterMark] {
    guard item?.isOnDevice == true else { return [] }
    return chapters.state.value?.marks ?? []
  }

  var gallery: NovelGalleryContent? {
    guard let listing = content.value??.listing else { return nil }
    return NovelGalleryContent(listing: listing, furthest: item?.progress?.furthest.chapter, showsLater: showsLaterPictures)
  }

  var sections: [NovelSection] { NovelSection.allCases.filter { $0 != .wiki || wikiPlace != nil } }

  var wikiPlace: WikiPlace? {
    guard let listing = content.value??.listing, listing.book?.wiki != nil, let first = listing.chapters.map(\.record.number).min() else { return nil }
    let furthest = item?.progress?.furthest
    let number = furthest.flatMap { place in listing.chapters.first { $0.record.chapter == place.chapter }?.record.number }
    return WikiPlace(chapter: number ?? first, isFinished: number != nil && furthest?.fraction == .end, first: first)
  }

  var resume: NovelResume? { item.map { NovelResume(item: $0, content: content.value ?? nil) } }

  var contentKey: ContentKey? {
    item.map { ContentKey(novel: novel, revision: $0.work.revision, isOnDevice: $0.isOnDevice) }
  }

  func observe() async {
    let (reads, novel) = (context.library.reads, novel)
    let stored = ChapterReads(stores: context.content.stores)
    async let detail: Void = detail.run { reads.observeDetail(of: novel) }
    async let shelves: Void = shelves.run { reads.observeShelves() }
    async let chapters: Void = chapters.run { stored.observeChapters(of: novel) }
    _ = await (detail, shelves, chapters)
  }

  var offers: [ContentOffer] { loadedOffers ?? [] }

  /// Whether a catalog can supply the chapters: until the offers are in, a work that names a source is taken to have one, so a file import never shows
  /// a download it cannot have.
  var canDownload: Bool {
    guard let loadedOffers else { return item?.work.source != nil }
    return !loadedOffers.isEmpty
  }

  func loadOffers() async {
    guard let item, !item.isOnDevice else {
      loadedOffers = []
      return
    }
    loadedOffers = await context.fetcher.offers(for: novel)
  }

  /// A library record keeps tags but no genres, so they come from the linked catalog's list on this device.
  func loadGenres() async {
    genres = await context.fetcher.genres(of: novel)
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

  /// A novel followed before its catalog went can still be unfollowed.
  var canFollow: Bool { item.map { $0.work.source != nil || $0.work.followed } ?? false }

  func setFollowed(_ followed: Bool) async {
    await perform { try await self.context.library.writes.follow(self.novel, followed) }
  }

  func toggle(_ shelf: UUID) async {
    guard let item else { return }
    await perform { try await self.context.toggle(shelf, of: item) }
  }

  func remove() async {
    await perform { try await self.context.remove(self.novel) }
  }

  func removeDownload() async {
    await perform {
      try await self.context.downloads.remove(self.novel)
      _ = await self.context.downloads.releaseLogged()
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
