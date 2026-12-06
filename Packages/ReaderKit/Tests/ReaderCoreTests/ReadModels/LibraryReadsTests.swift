import Foundation
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("LibraryReads", TestTimeLimit.standard)
struct LibraryReadsTests {
  private typealias F = ReaderStoreFixture

  @Test func shouldMergeTwoDevicesAsNewestCurrentAndFurthestOfAll() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 3, furthest: 7, at: 1_000)
    try await fixture.seedProgress(novel, on: fixture.otherDevice, chapter: 2, furthest: 5, at: 2_000)
    let progress = try #require(try await fixture.library().reads.detail(of: novel)?.item.progress)
    #expect(progress.current.device == fixture.otherDevice.id)
    #expect(progress.current.position.chapter == (try F.chapter("c2")))
    #expect(progress.furthest.chapter == (try F.chapter("c7")))
    #expect(progress.furthestChapterIndex == 6)
    #expect(progress.deviceRows.map(\.device) == [fixture.otherDevice.id, fixture.device.id])
    #expect(!progress.isApproximate)
  }

  @Test func shouldFallBackToTheNewestRowsFurthestAndSayItIsApproximateWithoutChapterOrder() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt", installed: false)
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 3, furthest: 7, at: 1_000)
    try await fixture.seedProgress(novel, on: fixture.otherDevice, chapter: 2, furthest: 5, at: 2_000)
    let item = try #require(try await fixture.library().reads.list().items.first)
    #expect(item.progress?.isApproximate == true)
    #expect(item.progress?.furthest.chapter == (try F.chapter("c5")))
    #expect(item.progress?.furthestChapterIndex == nil)
    #expect(item.newChapters == nil)
    #expect(item.bookFraction == nil)
    #expect(!item.isOnDevice)
  }

  @Test func shouldCountChaptersAfterTheFurthestOneOnlyWhenTheOrderIsKnown() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt", chapters: 10)
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 4, fraction: 500_000, at: 1_000)
    let item = try #require(try await fixture.library().reads.list().items.first)
    #expect(item.newChapters == 6)
    #expect(item.hasNewChapters)
    #expect(item.bookFraction == 0.35)
  }

  @Test func shouldReportAConflictOnlyWhenAnotherDeviceIsMoreThanOneChapterAheadAndNewer() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let reads = fixture.library().reads
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 3, at: 1_000)
    try await fixture.seedProgress(novel, on: fixture.otherDevice, chapter: 4, at: 2_000)
    #expect(try await reads.conflict(for: novel) == nil)
    try await fixture.seedProgress(novel, on: fixture.otherDevice, chapter: 5, at: 3_000)
    let conflict = try #require(try await reads.conflict(for: novel))
    #expect(conflict.otherDeviceName == "Anna’s iPad")
    #expect(conflict.chaptersAhead == 2)
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 3, at: 4_000)
    #expect(try await reads.conflict(for: novel) == nil)
  }

  @Test func shouldReportNoConflictWithoutChapterOrderOrWithoutAnyLocalRow() async throws {
    let fixture = try LibraryFixture()
    let ghost = try await fixture.seedWork("ghost", installed: false)
    let fresh = try await fixture.seedWork("fresh")
    try await fixture.seedProgress(ghost, on: fixture.device, chapter: 1, at: 1_000)
    try await fixture.seedProgress(ghost, on: fixture.otherDevice, chapter: 9, at: 2_000)
    try await fixture.seedProgress(fresh, on: fixture.otherDevice, chapter: 9, at: 2_000)
    let reads = fixture.library().reads
    #expect(try await reads.conflict(for: ghost) == nil)
    #expect(try await reads.conflict(for: fresh) == nil)
  }

  @Test func shouldFilterByStatusShelfFollowAndTitle() async throws {
    let fixture = try LibraryFixture()
    let salt = try await fixture.seedWork("salt", title: "Salt & Static", followed: true)
    let paper = try await fixture.seedWork("paper", title: "Paper Moons")
    _ = try await fixture.seedWork("bare", title: "Café Noir")
    let library = fixture.library()
    try await library.writes.setStatus(.reading, of: salt)
    try await library.writes.setStatus(.planned, of: paper)
    let shelf = try await library.writes.createShelf(named: "Favorites")
    try await library.writes.add(paper, toShelf: shelf)
    func titles(_ query: LibraryQuery) async throws -> [String] { try await library.reads.list(query).items.map(\.work.title) }
    #expect(try await titles(LibraryQuery(status: .reading)) == ["Salt & Static"])
    #expect(try await titles(LibraryQuery(shelf: shelf)) == ["Paper Moons"])
    #expect(try await titles(LibraryQuery(followedOnly: true)) == ["Salt & Static"])
    #expect(try await titles(LibraryQuery(search: "cafe")) == ["Café Noir"])
    #expect(try await titles(LibraryQuery(search: " MOON ")) == ["Paper Moons"])
    #expect(try await titles(LibraryQuery(status: .dropped)).isEmpty)
    #expect(try await titles(LibraryQuery(sort: .title)) == ["Café Noir", "Paper Moons", "Salt & Static"])
  }

  @Test func shouldSortByRecentProgressAndDateAdded() async throws {
    let fixture = try LibraryFixture()
    let alpha = try await fixture.seedWork("alpha", title: "Alpha", chapters: 10)
    let beta = try await fixture.seedWork("beta", title: "Beta", chapters: 10)
    let gamma = try await fixture.seedWork("gamma", title: "Gamma", chapters: 10)
    let library = fixture.library()
    for novel in [alpha, beta, gamma] {
      try await library.writes.setStatus(.reading, of: novel)
      fixture.clock.advance(10)
    }
    try await fixture.seedProgress(alpha, on: fixture.device, chapter: 2, at: 5_000)
    try await fixture.seedProgress(beta, on: fixture.device, chapter: 8, at: 3_000)
    func titles(_ sort: LibrarySort) async throws -> [String] { try await library.reads.list(LibraryQuery(sort: sort)).items.map(\.work.title) }
    #expect(try await titles(.recent) == ["Alpha", "Beta", "Gamma"])
    #expect(try await titles(.progress) == ["Beta", "Alpha", "Gamma"])
    #expect(try await titles(.dateAdded) == ["Gamma", "Beta", "Alpha"])
  }

  @Test func shouldContinueWithTheMostRecentUnfinishedWork() async throws {
    let fixture = try LibraryFixture()
    let done = try await fixture.seedWork("done")
    let dropped = try await fixture.seedWork("dropped")
    let active = try await fixture.seedWork("active")
    let library = fixture.library()
    try await library.writes.setStatus(.finished, of: done)
    try await library.writes.setStatus(.dropped, of: dropped)
    try await fixture.seedProgress(done, on: fixture.device, chapter: 9, at: 9_000)
    try await fixture.seedProgress(dropped, on: fixture.device, chapter: 9, at: 8_000)
    try await fixture.seedProgress(active, on: fixture.device, chapter: 2, fraction: 250_000, at: 1_000)
    let entry = try #require(try await library.reads.continueReading())
    #expect(entry.item.work.novel == active)
    #expect(entry.anchor.chapter == (try F.chapter("c2")))
    #expect(entry.anchor.fraction == (try F.fraction(250_000)))
  }

  @Test func shouldCountShelvedWorksThatAreStillInTheLibrary() async throws {
    let fixture = try LibraryFixture()
    let salt = try await fixture.seedWork("salt")
    let paper = try await fixture.seedWork("paper")
    let library = fixture.library()
    let shelf = try await library.writes.createShelf(named: "Favorites")
    _ = try await library.writes.createShelf(named: "Empty")
    try await library.writes.add(salt, toShelf: shelf)
    try await library.writes.add(paper, toShelf: shelf)
    #expect(try await library.reads.shelves().shelves.map(\.count) == [2, 0])
    try await library.writes.removeFromLibrary(paper)
    #expect(try await library.reads.shelves().shelves.map(\.count) == [1, 0])
  }

  @Test func shouldListGhostsThatAreNotOnThisDevice() async throws {
    let fixture = try LibraryFixture()
    let local = try await fixture.seedWork("local")
    let ghost = try await fixture.seedWork("ghost", installed: false)
    let items = try await fixture.library().reads.list(LibraryQuery(sort: .title)).items
    #expect(items.map(\.work.novel) == [ghost, local])
    #expect(items.map(\.isOnDevice) == [false, true])
  }

  @Test func shouldEmitAgainAfterAWriteAndAfterContentArrives() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt", installed: false)
    let library = fixture.library()
    var lists = library.reads.observeList().makeAsyncIterator()
    #expect(try await lists.next()?.items.first?.status == nil)
    try await library.writes.setStatus(.reading, of: novel)
    #expect(try await lists.next()?.items.first?.status == .known(.reading))
    fixture.content.install(novel, chapters: try fixture.chapters(10))
    #expect(try await lists.next()?.items.first?.isOnDevice == true)
  }

  @Test func shouldEmitTheNovelDetailAndConflictAfterProgressArrives() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    var details = library.reads.observeDetail(of: novel).makeAsyncIterator()
    var conflicts = library.reads.observeConflict(for: novel).makeAsyncIterator()
    #expect(try await details.next()??.item.progress == nil)
    #expect(try await conflicts.next() == .some(nil))
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 1, at: 1_000)
    try await fixture.seedProgress(novel, on: fixture.otherDevice, chapter: 6, at: 2_000)
    var latest: ProgressConflict?
    while latest == nil, let next = try await conflicts.next() { latest = next }
    #expect(latest?.chaptersAhead == 5)
    var progress: MergedProgress?
    while progress?.deviceRows.count != 2, let next = try await details.next() { progress = next?.item.progress }
    #expect(progress?.current.device == fixture.otherDevice.id)
  }

  @Test func shouldDegradeAWorkWhoseChapterOrderFailsInsteadOfFailingTheList() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    _ = try await fixture.seedWork("other")
    try await fixture.seedProgress(novel, on: fixture.device, chapter: 3, furthest: 7, at: 1_000)
    try await fixture.seedProgress(novel, on: fixture.otherDevice, chapter: 2, furthest: 5, at: 2_000)
    fixture.content.failOrdering(true)
    let reads = fixture.library().reads
    let items = try await reads.list().items
    #expect(items.count == 2)
    #expect(items.first { $0.work.novel == novel }?.progress?.isApproximate == true)
    #expect(try await reads.continueReading()?.item.work.novel == novel)
    #expect(try await reads.conflict(for: novel) == nil)
  }

  @Test func shouldOnlyListShelvesThatStillExistOnAnItem() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    let shelf = try await library.writes.createShelf(named: "Gone soon")
    try await library.writes.add(novel, toShelf: shelf)
    let ghostShelf = UUID()
    _ = try await fixture.stores.main.write { transaction in
      try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.shelves.append(ghostShelf) }
    }
    #expect(try await library.reads.list().items.first?.shelves == [shelf])
  }

  @Test func shouldNotEmitWhenAWriteLeavesTheOutputUnchanged() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    var lists = library.reads.observeList().makeAsyncIterator()
    _ = try await lists.next()
    try await library.writes.updateSettings { $0.textSize = 18 }
    try await library.writes.setStatus(.reading, of: novel)
    #expect(try await lists.next()?.items.first?.status == .known(.reading))
  }

  @Test func shouldFinishTheObservationWithATypedErrorWhenAReadFails() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let library = fixture.library()
    var lists = library.reads.observeList().makeAsyncIterator()
    _ = try await lists.next()
    fixture.content.failPresence(true)
    try await library.writes.setStatus(.reading, of: novel)
    do {
      while try await lists.next() != nil {}
      Issue.record("the observation ended without an error")
    } catch let error as LibraryError {
      #expect(error.code == "library.content")
    }
  }
}
