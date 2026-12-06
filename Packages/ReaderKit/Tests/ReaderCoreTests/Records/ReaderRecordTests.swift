import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("Reader records", TestTimeLimit.quick)
struct ReaderRecordTests {
  private typealias F = ReaderStoreFixture

  private func roundTrip<Record: ReaderRecord>(_ record: Record, in stores: ReaderStores) async throws {
    let store = stores.store(for: Record.kind)
    _ = try await store.write { transaction in try record.create(in: &transaction) }
    let read = try await store.read { transaction in try Record.read(record.ref, in: transaction) }
    #expect(read == .readable(ReaderEntry(record: record, isRemoved: false)), "\(Record.kind.rawValue) did not round-trip")
  }

  private func exchange(_ first: VaultStore, _ second: VaultStore) async throws {
    let fromFirst = try await first.pendingChanges(limit: Int.max).map(\.line)
    let fromSecond = try await second.pendingChanges(limit: Int.max).map(\.line)
    _ = try await second.applyRemote(fromFirst)
    _ = try await first.applyRemote(fromSecond)
  }

  private func expectInvalid<Record: ReaderRecord>(_ record: Record, field: String) async throws {
    let store = try ReaderStores.openInMemory().store(for: Record.kind)
    do {
      _ = try await store.write { transaction in try record.create(in: &transaction) }
      Issue.record("\(Record.kind.rawValue) with an invalid \(field) was written")
    } catch {
      guard case .aborted(let inner) = error, case .invalidRecord(_, .invalid(let refused))? = inner as? ReaderRecordError else {
        throw ReaderFixtureError(description: "unexpected \(error)")
      }
      #expect(refused == field)
    }
    #expect(try await store.pendingChanges(limit: 10).isEmpty)
  }

  @Test func shouldRoundTripEveryKindThroughTheStoreThatDeclaresIt() async throws {
    let stores = try ReaderStores.openInMemory()
    let novel = try F.novel()
    let chapter = try F.chapter("c-9f2a")
    try await roundTrip(try F.work(), in: stores)
    try await roundTrip(WorkRecord(novel: try F.novel("paper-moons"), title: "Paper Moons", chapterCount: 0), in: stores)
    try await roundTrip(try F.progress(), in: stores)
    try await roundTrip(
      ReadingStatusRecord(novel: novel, status: .known(.onHold), rating: 4, shelves: [F.shelf], addedAtMillis: 1_765_000_000_000, finishedAtMillis: 1_765_100_000_000),
      in: stores)
    try await roundTrip(ShelfRecord(id: F.shelf, name: "Favorites", order: 2), in: stores)
    try await roundTrip(
      BookmarkRecord(
        id: F.uuid("0190f3a0-0000-7000-8000-0000000000b1"), novel: novel, chapter: chapter, paragraphIndex: 3, paragraphHash: try F.paragraph("deadbeef"),
        note: "The clock.", createdAtMillis: 1_765_000_000_000), in: stores)
    try await roundTrip(SourceRecord(id: F.source, name: "Public Repository", url: try F.url("https://novels.example.org/"), indexedAtMillis: 1_765_000_000_000), in: stores)
    var settings = ReaderSettingsRecord()
    settings.appTheme = .known(.dark)
    settings.readerTheme = .known(.paper)
    settings.readingMode = .known(.paged)
    settings.font = .known(.serif)
    settings.textSize = 18
    settings.lineHeightPercent = 150
    settings.marginPoints = 24
    settings.paragraphSpacingPercent = 50
    settings.firstLineIndent = true
    settings.justified = false
    settings.hyphenated = true
    settings.tapZones = .known(.swapped)
    settings.checksInBackground = true
    settings.checksOnWiFiOnly = true
    settings.notifiesNewChapters = false
    settings.downloadsAutomatically = false
    settings.automaticDownloadLimitBytes = 5_000_000
    try await roundTrip(settings, in: stores)
    try await roundTrip(
      BookRecord(
        novel: novel, title: "Salt & Static", author: "Ines Okafor", language: "en", direction: .known(.ltr), publicationStatus: .known(.ongoing), revision: "9c1e",
        plannedChapters: 60, chapters: [chapter, try F.chapter("#2")]), in: stores)
    try await roundTrip(try F.chapterRecord(), in: stores)
    try await roundTrip(ChapterRecord(novel: novel, chapter: try F.chapter("#2"), number: 2, title: "Two", sha256: try F.hash("c"), words: 0, byteCount: 0), in: stores)
    try await roundTrip(
      BookImageRecord(
        novel: novel, role: .known(.scene), sha256: try F.hash("d"), chapter: chapter, blob: try F.blob(), contentType: "image/jpeg", byteCount: 81_920, caption: "The lamp",
        position: 1), in: stores)
  }

  @Test func shouldKeepAValueANewerBuildWroteWhenEditingAnotherField() async throws {
    let stores = try ReaderStores.openInMemory()
    let novel = try F.novel()
    let status = ReadingStatusRecord(novel: novel, status: .unknown("rereading"), addedAtMillis: 1)
    _ = try await stores.main.write { transaction in try status.create(in: &transaction) }
    _ = try await stores.main.write { transaction in try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.rating = 5 } }
    let read = try await stores.main.read { transaction in try ReadingStatusRecord.read(key: .status(novel), in: transaction) }
    #expect(read.entry?.record.status == .unknown("rereading"))
    #expect(read.entry?.record.status.known == nil)
    #expect(read.entry?.record.rating == 5)
  }

  @Test func shouldKeepEditsOfDifferentFieldsMadeOnTwoDevicesAtOnce() async throws {
    let first = try ReaderStore.openInMemory(.main)
    let second = try ReaderStore.openInMemory(.main)
    let work = try F.work()
    _ = try await first.write { transaction in try work.create(in: &transaction) }
    try await exchange(first, second)
    _ = try await first.write { transaction in try WorkRecord.edit(key: work.key, in: &transaction) { $0.title = "Salt and Static" } }
    _ = try await second.write { transaction in try WorkRecord.edit(key: work.key, in: &transaction) { $0.followed = false } }
    try await exchange(first, second)
    for store in [first, second] {
      let read = try await store.read { transaction in try WorkRecord.read(key: work.key, in: transaction) }
      #expect(read.entry?.record.title == "Salt and Static")
      #expect(read.entry?.record.followed == false)
    }
  }

  @Test func shouldKeepSettingsTwoDevicesChangedAtOnceWithoutWritingDefaults() async throws {
    let first = try ReaderStore.openInMemory(.main)
    let second = try ReaderStore.openInMemory(.main)
    _ = try await first.write { transaction in try ReaderSettingsRecord.update(in: &transaction) { $0.textSize = 22 } }
    _ = try await second.write { transaction in try ReaderSettingsRecord.update(in: &transaction) { $0.appTheme = .known(.light) } }
    try await exchange(first, second)
    for store in [first, second] {
      let settings = try #require(try await store.read { transaction in try ReaderSettingsRecord.read(in: transaction) }.entry?.record)
      #expect(settings.textSize == 22)
      #expect(settings.appTheme == .known(.light))
      #expect(settings.font == nil)
    }
    let unchanged = try await first.write { transaction in try ReaderSettingsRecord.update(in: &transaction) { $0.textSize = 22 } }
    #expect(unchanged == nil)
  }

  @Test func shouldKeepEachDevicesPlaceInItsOwnRow() async throws {
    let first = try ReaderStore.openInMemory(.main)
    let second = try ReaderStore.openInMemory(.main)
    let ahead = try F.progress(device: F.device, chapter: "c-0014", millionths: 300_000, at: 2)
    let behind = try F.progress(device: F.otherDevice, chapter: "c-0003", millionths: 900_000, at: 3)
    _ = try await first.write { transaction in try ahead.save(in: &transaction) }
    _ = try await second.write { transaction in try behind.save(in: &transaction) }
    try await exchange(first, second)
    for store in [first, second] {
      let rows = try await store.read { transaction in try ReadingProgressRecord.listing(of: try F.novel(), in: transaction) }
      #expect(rows.entries.map(\.record).sorted { $0.device.lowercasedString < $1.device.lowercasedString } == [ahead, behind])
      #expect(rows.unreadable == 0)
    }
    let elsewhere = try await first.read { transaction in try ReadingProgressRecord.listing(of: try F.novel("paper-moons"), in: transaction) }
    #expect(elsewhere.entries.isEmpty)
  }

  @Test func shouldCreateOnSaveWhenAbsentAndWriteOnlyTheChangeWhenPresent() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let shelf = ShelfRecord(id: F.shelf, name: "Later", order: 0)
    let created = try await store.write { transaction in try shelf.save(in: &transaction) }
    #expect(created != nil)
    let unchanged = try await store.write { transaction in try shelf.save(in: &transaction) }
    #expect(unchanged == nil)
    _ = try await store.write { transaction in try ShelfRecord.remove(id: F.shelf, in: &transaction) }
    let moved = ShelfRecord(id: F.shelf, name: "Later", order: 3)
    _ = try await store.write { transaction in try moved.save(in: &transaction) }
    let read = try await store.read { transaction in try ShelfRecord.read(id: F.shelf, in: transaction) }
    #expect(read == .readable(ReaderEntry(record: moved, isRemoved: true)), "a save never brings a removed record back")
  }

  @Test func shouldKeepARemovedRecordRemovedOnSaveUntilItIsRestored() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let work = try F.work()
    _ = try await store.write { transaction in try work.create(in: &transaction) }
    _ = try await store.write { transaction in try WorkRecord.remove(work.ref, in: &transaction) }
    let retitled = try F.work().with { $0.title = "Salt and Static" }
    _ = try await store.write { transaction in try retitled.save(in: &transaction) }
    #expect(try await store.read { transaction in try WorkRecord.read(key: work.key, in: transaction) } == .readable(ReaderEntry(record: retitled, isRemoved: true)))
    _ = try await store.write { transaction in try WorkRecord.restore(work.ref, in: &transaction) }
    #expect(try await store.read { transaction in try WorkRecord.read(key: work.key, in: transaction) } == .readable(ReaderEntry(record: retitled, isRemoved: false)))
  }

  @Test func shouldRemoveAndRestoreAndListRemovedRecordsFlagged() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let shelves = [ShelfRecord(id: F.shelf, name: "Later", order: 0), ShelfRecord(id: F.uuid("0190f3a0-0000-7000-8000-0000000000e2"), name: "Done", order: 1)]
    _ = try await store.write { transaction in for shelf in shelves { try shelf.create(in: &transaction) } }
    _ = try await store.write { transaction in try ShelfRecord.remove(id: F.shelf, in: &transaction) }
    let listed = try await store.read { transaction in try ShelfRecord.listing(in: transaction) }
    #expect(Dictionary(uniqueKeysWithValues: listed.entries.map { ($0.record.id, $0.isRemoved) }) == [shelves[0].id: true, shelves[1].id: false])
    _ = try await store.write { transaction in try ShelfRecord.restore(ShelfRecord.ref(F.shelf), in: &transaction) }
    #expect(try await store.read { transaction in try ShelfRecord.read(id: F.shelf, in: transaction) }.entry?.isRemoved == false)
  }

  @Test func shouldRefuseToEditOrRemoveARecordThatIsNotThere() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let attempts: [@Sendable (inout WriteTransaction) throws -> Void] = [
      { transaction in _ = try ShelfRecord.edit(id: F.shelf, in: &transaction) { $0.name = "x" } },
      { transaction in _ = try ShelfRecord.remove(id: F.shelf, in: &transaction) },
    ]
    for attempt in attempts {
      do {
        try await store.write { transaction in try attempt(&transaction) }
        Issue.record("a missing shelf was written")
      } catch {
        guard case .aborted(let inner) = error, case .absent(let ref)? = inner as? ReaderRecordError else { throw ReaderFixtureError(description: "unexpected \(error)") }
        #expect(ref == ShelfRecord.ref(F.shelf))
      }
    }
  }

  @Test func shouldRefuseToChangeAFirstWriterField() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let novel = try F.novel()
    _ = try await store.write { transaction in try ReadingStatusRecord(novel: novel, addedAtMillis: 1).create(in: &transaction) }
    do {
      _ = try await store.write { transaction in try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.addedAtMillis = 2 } }
      Issue.record("added_at_millis was rewritten")
    } catch {
      guard case .aborted(let inner) = error, case .firstWriterField(let kind, let field)? = inner as? ReaderRecordError else {
        throw ReaderFixtureError(description: "unexpected \(error)")
      }
      #expect(kind == "rd_status")
      #expect(field == "added_at_millis")
    }
  }

  @Test func shouldRefuseARecordNoBuildCouldReadBack() async throws {
    let novel = try F.novel()
    let chapter = try F.chapter("c-1")
    try await expectInvalid(ReadingStatusRecord(novel: novel, rating: 6, addedAtMillis: 1), field: "rating")
    try await expectInvalid(WorkRecord(novel: novel, title: "x", chapterCount: -1), field: "chapter_count")
    try await expectInvalid(BookRecord(novel: novel, title: "x", chapters: [chapter, chapter]), field: "chapters")
    try await expectInvalid(ReadingStatusRecord(novel: novel, shelves: [F.shelf, F.shelf], addedAtMillis: 1), field: "shelves")
    try await expectInvalid(ChapterRecord(novel: novel, chapter: chapter, number: 1, title: "x", sha256: try F.hash("e"), words: -3, byteCount: 0), field: "words")
    var settings = ReaderSettingsRecord()
    settings.textSize = 0
    try await expectInvalid(settings, field: "text_size")
  }

  @Test func shouldCountUnreadableRecordsInAListingAndNameTheField() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let broken = ShelfRecord.ref(F.uuid("0190f3a0-0000-7000-8000-0000000000e9"))
    let work = try F.work()
    _ = try await store.write { transaction in
      _ = try transaction.set(broken, ["name": "Broken", "order": "first", "removed": false])
      _ = try ShelfRecord(id: F.shelf, name: "Fine", order: 0).create(in: &transaction)
      _ = try transaction.set(
        work.ref, work.members.values.merging(work.identityMembers) { $1 }.merging(["source": ["source": .string(F.source.lowercasedString), "token": "x"]]) { $1 })
    }
    let listing = try await store.read { transaction in try ShelfRecord.listing(in: transaction) }
    #expect(listing.entries.map(\.record.name) == ["Fine"])
    #expect(listing.unreadable == 1)
    #expect(try await store.read { transaction in try ShelfRecord.read(broken, in: transaction) } == .unreadable(.invalid(field: "order")))
    #expect(try await store.read { transaction in try WorkRecord.read(key: work.key, in: transaction) } == .unreadable(.invalid(field: "source")))
    #expect(try await store.read { transaction in try WorkRecord.read(ShelfRecord.ref(F.shelf), in: transaction) } == .unreadable(.identity(ShelfRecord.ref(F.shelf))))
  }

  @Test func shouldHoldFractionsAsExactMillionths() throws {
    #expect(ReadingFraction(clamping: 0.62).millionths == 620_000)
    #expect(ReadingFraction(clamping: 1.7) == .end)
    #expect(ReadingFraction(clamping: -0.2) == .start)
    #expect(ReadingFraction(clamping: .nan) == .start)
    #expect(ReadingFraction(millionths: 1_000_001) == nil)
    #expect(ReadingFraction(stored: .int(-1)) == nil)
    #expect(ReadingFraction(stored: .string("0.5")) == nil)
    #expect(try F.fraction(250_000).value == 0.25)
  }

  @Test func shouldAcceptOnlyHttpSourcesWithAHostAndNoCredentials() {
    #expect(SourceURL("https://novels.example.org/catalog/") != nil)
    #expect(SourceURL("http://localhost:8080") != nil)
    for refused in [
      "ftp://novels.example.org", "https://", "novels.example.org", "https://reader:secret@novels.example.org", "file:///tmp/catalog",
      "https://novels.example.org/?token=abc", "https://novels.example.org/index.json?access_token=abc", "https://novels.example.org/#abc", "https://novels.example.org/?",
    ] {
      #expect(SourceURL(refused) == nil, "\(refused) was accepted")
    }
  }

  @Test func shouldAcceptOnlyLowerCaseHexDigests() {
    #expect(ContentDigest(String(repeating: "A", count: 64)) == nil)
    #expect(ContentDigest(String(repeating: "a", count: 63)) == nil)
    #expect(ParagraphHash("abc") == nil)
    #expect(ParagraphHash("0123abcd") != nil)
  }
}
