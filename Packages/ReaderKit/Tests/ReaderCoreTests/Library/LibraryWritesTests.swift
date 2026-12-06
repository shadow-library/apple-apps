import Foundation
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("LibraryWrites", TestTimeLimit.standard)
struct LibraryWritesTests {
  private typealias F = ReaderStoreFixture

  @Test func shouldStampFinishedAtOnFinishAndClearItWhenLeavingFinished() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let writes = fixture.library().writes
    try await writes.setStatus(.reading, of: novel)
    #expect(try await fixture.status(novel)?.finishedAtMillis == nil)
    try await writes.setStatus(.finished, of: novel)
    let finishedAt = try await fixture.status(novel)?.finishedAtMillis
    #expect(finishedAt == fixture.clock.date.epochMillis)
    fixture.clock.advance(60)
    try await writes.setStatus(.finished, of: novel)
    #expect(try await fixture.status(novel)?.finishedAtMillis == finishedAt)
    try await writes.setStatus(.onHold, of: novel)
    let record = try await fixture.status(novel)
    #expect(record?.finishedAtMillis == nil)
    #expect(record?.status == .known(.onHold))
  }

  @Test func shouldRefuseStatusChangesOfWorksThatAreNotInTheLibrary() async throws {
    let fixture = try LibraryFixture()
    let writes = fixture.library().writes
    await #expect(throws: LibraryError.self) { try await writes.setStatus(.reading, of: try F.novel("ghost")) }
    await #expect(throws: LibraryError.self) { try await writes.setRating(6, of: try F.novel("ghost")) }
  }

  @Test func shouldKeepRatingsWithinOneToFiveAndAllowClearingThem() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let writes = fixture.library().writes
    try await writes.setRating(4, of: novel)
    #expect(try await fixture.status(novel)?.rating == 4)
    await #expect(throws: LibraryError.self) { try await writes.setRating(0, of: novel) }
    try await writes.setRating(nil, of: novel)
    #expect(try await fixture.status(novel)?.rating == nil)
  }

  @Test func shouldDeleteAShelfFromEveryStatusWithoutDeletingWorks() async throws {
    let fixture = try LibraryFixture()
    let first = try await fixture.seedWork("salt")
    let second = try await fixture.seedWork("paper")
    let library = fixture.library()
    let favorites = try await library.writes.createShelf(named: " Favorites ")
    let later = try await library.writes.createShelf(named: "Later")
    try await library.writes.add(first, toShelf: favorites)
    try await library.writes.add(first, toShelf: later)
    try await library.writes.add(second, toShelf: favorites)
    try await library.writes.add(second, toShelf: favorites)
    #expect(try await fixture.status(second)?.shelves == [favorites])
    try await library.writes.deleteShelf(favorites)
    #expect(try await fixture.status(first)?.shelves == [later])
    #expect(try await fixture.status(second)?.shelves == [])
    let shelves = try await library.reads.shelves().shelves
    #expect(shelves.map(\.shelf.name) == ["Later"])
    #expect(try await library.reads.list().items.count == 2)
    await #expect(throws: LibraryError.self) { try await library.writes.add(first, toShelf: favorites) }
  }

  @Test func shouldReorderShelvesKeepingUnnamedOnesAfterTheNamedOnes() async throws {
    let fixture = try LibraryFixture()
    let library = fixture.library()
    let one = try await library.writes.createShelf(named: "One")
    let two = try await library.writes.createShelf(named: "Two")
    let three = try await library.writes.createShelf(named: "Three")
    try await library.writes.reorderShelves([three, one])
    #expect(try await library.reads.shelves().shelves.map(\.shelf.id) == [three, one, two])
    try await library.writes.renameShelf(two, to: "Second")
    #expect(try await library.reads.shelves().shelves.last?.shelf.name == "Second")
    await #expect(throws: LibraryError.self) { try await library.writes.createShelf(named: "  ") }
  }

  @Test func shouldToggleFollowOnTheWork() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    try await library.writes.follow(novel, true)
    #expect(try await library.reads.detail(of: novel)?.followed == true)
    try await library.writes.follow(novel, false)
    #expect(try await library.reads.detail(of: novel)?.followed == false)
  }

  @Test func shouldAddABookmarkOnceAndRemoveItOnRequest() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    let anchor = ReadingAnchor(chapter: try F.chapter("c2"), fraction: try F.fraction(300_000), paragraphIndex: 4, paragraphHash: try F.paragraph("deadbeef"))
    let id = try await library.writes.addBookmark(to: novel, at: anchor, note: "The clock")
    let again = try await library.writes.addBookmark(to: novel, at: anchor)
    #expect(again == id)
    #expect(try await library.reads.detail(of: novel)?.bookmarks.map(\.note) == ["The clock"])
    try await library.writes.removeBookmark(id)
    #expect(try await library.reads.detail(of: novel)?.bookmarks.isEmpty == true)
    await #expect(throws: LibraryError.self) { try await library.writes.removeBookmark(id) }
  }

  @Test func shouldRemoveTheWorkAndItsBookmarksFromTheLibrary() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    try await library.writes.setStatus(.reading, of: novel)
    try await library.writes.addBookmark(to: novel, at: ReadingAnchor(chapter: try F.chapter("c1"), fraction: .start, paragraphIndex: 0, paragraphHash: nil))
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 3, at: 1)
    try await library.writes.removeFromLibrary(novel)
    #expect(try await library.reads.list().items.isEmpty)
    #expect(try await library.reads.detail(of: novel) == nil)
    #expect(try await library.reads.continueReading() == nil)
    let bookmarks = try await fixture.stores.main.read { transaction in try BookmarkRecord.listing(in: transaction) }.entries
    #expect(bookmarks.allSatisfy { $0.isRemoved })
    await #expect(throws: LibraryError.self) { try await library.writes.follow(novel, true) }
  }

  @Test func shouldKeepSourcesUniqueByURLAndNeverStoreAToken() async throws {
    let fixture = try LibraryFixture()
    let library = fixture.library()
    let url = try F.url("https://novels.example.org/")
    let id = try await library.writes.addSource(named: "Public", at: url)
    await #expect(throws: LibraryError.self) { try await library.writes.addSource(named: "Again", at: url) }
    try await library.writes.renameSource(id, to: "Renamed")
    try await library.writes.markSourceIndexed(id)
    let listing = try await fixture.stores.main.read { transaction in try SourceRecord.listing(in: transaction) }
    #expect(listing.entries.map(\.record.name) == ["Renamed"])
    #expect(listing.entries.first?.record.indexedAtMillis == fixture.clock.date.epochMillis)
    try await library.writes.removeSource(id)
    await #expect(throws: LibraryError.self) { try await library.writes.removeSource(id) }
    #expect(SourceURL("https://user:secret@novels.example.org/") == nil)
  }

  @Test func shouldWriteOnlyTheChangedSettingsFields() async throws {
    let fixture = try LibraryFixture()
    let writes = fixture.library().writes
    try await writes.updateSettings { $0.textSize = 20 }
    let before = try await fixture.stores.main.pendingChanges(limit: 100).count
    try await writes.updateSettings { $0.textSize = 20 }
    #expect(try await fixture.stores.main.pendingChanges(limit: 100).count == before)
    try await writes.updateSettings { $0.justified = true }
    let record = try await fixture.stores.main.read { transaction in try ReaderSettingsRecord.read(key: .settings, in: transaction) }.entry?.record
    #expect(record?.textSize == 20)
    #expect(record?.justified == true)
    #expect(record?.font == nil)
  }

  @Test func shouldUpdateTheNoteWhenTheSameBookmarkIsAddedAgainWithOne() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    let anchor = ReadingAnchor(chapter: try F.chapter("c2"), fraction: try F.fraction(300_000), paragraphIndex: 4, paragraphHash: nil)
    try await library.writes.addBookmark(to: novel, at: anchor)
    try await library.writes.addBookmark(to: novel, at: anchor, note: "Later")
    try await library.writes.addBookmark(to: novel, at: anchor)
    #expect(try await library.reads.detail(of: novel)?.bookmarks.map(\.note) == ["Later"])
  }

  @Test func shouldBringARemovedWorkBackWithItsBookmarksAndAFreshStatus() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    try await library.writes.setStatus(.finished, of: novel)
    try await library.writes.setRating(5, of: novel)
    try await library.writes.addBookmark(to: novel, at: ReadingAnchor(chapter: try F.chapter("c1"), fraction: .start, paragraphIndex: 0, paragraphHash: nil))
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 3, at: 1)
    try await library.writes.removeFromLibrary(novel)
    try await library.writes.restoreToLibrary(novel)
    let detail = try #require(try await library.reads.detail(of: novel))
    #expect(detail.bookmarks.count == 1)
    #expect(detail.item.status == .known(.reading))
    #expect(detail.item.finishedAtMillis == nil)
    #expect(detail.item.rating == 5)
    #expect(detail.item.progress?.current.position.chapter == (try F.chapter("c3")))
  }

  @Test func shouldRestoreToPlannedWhenThereIsNoProgressAndLeaveOtherStatusesAlone() async throws {
    let fixture = try LibraryFixture()
    let fresh = try await fixture.seedWork("fresh")
    let held = try await fixture.seedWork("held")
    let library = fixture.library()
    try await library.writes.setStatus(.dropped, of: fresh)
    try await library.writes.setStatus(.onHold, of: held)
    for novel in [fresh, held] {
      try await library.writes.removeFromLibrary(novel)
      try await library.writes.restoreToLibrary(novel)
    }
    #expect(try await fixture.status(fresh)?.status == .known(.planned))
    #expect(try await fixture.status(held)?.status == .known(.onHold))
    await #expect(throws: LibraryError.self) { try await library.writes.restoreToLibrary(try F.novel("never")) }
  }

  @Test func shouldLeaveALiveFinishedWorkUntouchedWhenRestoredAgain() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    try await library.writes.setStatus(.finished, of: novel)
    let before = try await fixture.status(novel)
    fixture.clock.advance(60)
    try await library.writes.restoreToLibrary(novel)
    #expect(try await fixture.status(novel) == before)
    #expect(before?.finishedAtMillis != nil)
  }
}
