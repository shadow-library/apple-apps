import Foundation
import ReaderCore
import ShadowAppShell
import ShadowStore
import Testing

@testable import Reader

@MainActor
@Suite("NovelPageModel", TestTimeLimit.standard)
struct NovelPageModelTests {
  @Test("should show a novel not on this device as a ghost with its download offers")
  func shouldShowGhost() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let offer = ContentOffer(id: "catalog-1", name: "Shelf Catalog", detail: nil)
    let model = NovelPageModel(novel: package.novel, context: harness.context(fetcher: FixedOffers(offers: [offer])))
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.item != nil }

    await model.loadOffers()

    #expect(model.item?.isOnDevice == false)
    #expect(model.content == .loaded(nil))
    #expect(model.offers == [offer])
    #expect(model.resume == .start(nil))
  }

  @Test("should start at the first chapter when nothing was read")
  func shouldStartAtFirstChapter() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let model = NovelPageModel(novel: package.novel, context: harness.context(onDevice: [package.novel]))
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.content.value??.listing.chapters.count == 2 }

    #expect(model.resume == .start(ChapterID("c1")))
    #expect(model.marks.map(\.state) == [.unread, .unread])
    #expect((model.content.value??.bytes ?? 0) > 0)
  }

  @Test("should remove the download and keep the novel, then remove the novel with it")
  func shouldRemoveFromThePage() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let model = NovelPageModel(novel: package.novel, context: harness.context(onDevice: [package.novel]))

    await model.removeDownload()
    #expect(try await harness.content.hasContent(package.novel) == false)
    #expect(try await harness.library().reads.detail(of: package.novel) != nil)

    try await harness.add(package)
    await model.remove()
    #expect(try await harness.content.hasContent(package.novel) == false)
    #expect(try await harness.library().reads.detail(of: package.novel) == nil)
    #expect(model.failure == nil)
  }

  @Test("should offer to follow only a novel with a catalog, or one already followed")
  func shouldOfferFollowing() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let model = NovelPageModel(novel: package.novel, context: harness.context(onDevice: [package.novel]))
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.item != nil }
    #expect(!model.canFollow)

    await model.setFollowed(true)
    try await LibraryHarness.eventually { model.item?.work.followed == true }
    #expect(model.canFollow)
  }

  @Test("should tell a shelf's name apart from another shelf's whatever its case")
  func shouldRefuseTakenShelfNames() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let library = harness.library()
    let shelf = try await library.writes.createShelf(named: "Night reading")
    let shelves = ReadObserver<ShelfList>()
    let observing = Task { await shelves.run { library.reads.observeShelves() } }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { shelves.state.value?.shelves.isEmpty == false }
    let list = try #require(shelves.state.value)

    #expect(list.isTaken("night READING"))
    #expect(!list.isTaken("night READING", except: shelf))
    #expect(!list.isTaken("Night"))
  }

  @Test("should mark the chapters the latest import added or changed")
  func shouldMarkLatestChanges() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    try await harness.add(try LibraryHarness.package())
    let update = try LibraryHarness.package(
      revision: "r2",
      chapters: [
        FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "It rained."), FixtureChapter(id: "c2", number: 2, title: "The Stair", text: "She climbed fast."),
        FixtureChapter(id: "c3", number: 3, title: "The Landing", text: "Then she stopped."),
      ])
    try await harness.add(update)
    let model = NovelPageModel(novel: update.novel, context: harness.context(onDevice: [update.novel]))
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.marks.count == 3 }

    #expect(model.marks.map(\.change) == [nil, .updated, .updated])
  }

  @Test("should follow the reading place into the chapter marks and show nothing once the download is removed")
  func shouldFollowProgressAndRemoval() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let context = harness.context(onDevice: [package.novel])
    let model = NovelPageModel(novel: package.novel, context: context)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.marks.count == 2 }
    let second = try #require(ChapterID("c2"))

    let progress = ReadingProgressRecord(
      novel: package.novel, device: UUID(), position: ReadingPosition(chapter: second, fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 0),
      furthest: FurthestPosition(chapter: second, fraction: ReadingFraction(clamping: 0.5)), updatedAtMillis: 1, deviceName: "Test")
    _ = try await harness.stores.main.write { transaction in try progress.create(in: &transaction) }
    try await LibraryHarness.eventually { model.marks.map(\.state) == [.read, .current] }

    try await context.downloads.remove(package.novel)
    try await LibraryHarness.eventually { model.content.value??.listing.chapters.isEmpty == true }
    #expect(model.content.value??.bytes == 0)
  }

  @Test("should report a novel removed from the library as missing")
  func shouldReportMissing() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let context = harness.context()
    let model = NovelPageModel(novel: package.novel, context: context)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.item != nil }

    try await context.library.writes.removeFromLibrary(package.novel)

    try await LibraryHarness.eventually { model.isMissing }
  }
}
