import Foundation
import ReaderCore
import ShadowAppShell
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

    await model.loadContent()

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
    try await LibraryHarness.eventually { model.item != nil }

    await model.loadContent()

    #expect(model.resume == .start(ChapterID("c1")))
    #expect(model.marks.map(\.state) == [.unread, .unread])
    #expect((model.content.value??.bytes ?? 0) > 0)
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
    try await LibraryHarness.eventually { model.item != nil }

    await model.loadContent()

    #expect(model.marks.map(\.change) == [nil, .updated, .updated])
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
