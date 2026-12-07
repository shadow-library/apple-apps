import Foundation
import ReaderCore
import ShadowAppShell
import Testing

@testable import Reader

@MainActor
@Suite("LibraryModel", TestTimeLimit.standard)
struct LibraryModelTests {
  @Test("should keep the sort and layout chosen on this device")
  func shouldKeepPreferences() throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = LibraryModel(context: harness.context())

    model.sort = .title
    model.layout = .list

    let reopened = LibraryModel(context: harness.context())
    #expect(reopened.sort == .title)
    #expect(reopened.layout == .list)
  }

  @Test("should query the chosen status and stop narrowing by a shelf that is gone")
  func shouldDropMissingShelf() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = LibraryModel(context: harness.context())
    model.filter = .finished
    model.shelf = UUID()
    let observing = Task { await model.observeLibrary() }
    defer { observing.cancel() }

    try await LibraryHarness.eventually { model.shelves.state.value != nil }

    #expect(model.activeShelf == nil)
    #expect(model.query.status == .finished)
    #expect(model.query.shelf == nil)
  }

  @Test("should narrow the list to titles matching the search, ignoring case and accents")
  func shouldNarrowToMatches() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    try await harness.add(try LibraryHarness.package())
    let other = try LibraryHarness.package(novel: "salt-road", title: "Salt Road")
    try await harness.add(other)
    let model = LibraryModel(context: harness.context())
    model.filter = .all
    let observing = Task { await model.observeList() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.list.state.value?.items.count == 2 }

    model.search = "SÁLT"
    await model.runSearch()

    #expect(model.shownItems?.map(\.work.novel) == [other.novel])
    #expect(!model.showsContinueReading)
  }

  @Test("should remove a novel's download when it leaves the library")
  func shouldRemoveDownloadWithNovel() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let index = RecordingSearchIndex()
    let model = LibraryModel(context: harness.context(onDevice: [package.novel], searchIndex: index))
    model.filter = .all
    let observing = Task { await model.observeList() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.list.state.value?.items.count == 1 }
    let item = try #require(model.list.state.value?.items.first)

    await model.remove(item)

    #expect(model.failure == nil)
    #expect(try await !harness.content.hasContent(package.novel))
    #expect(await index.removed == [package.novel])
    try await LibraryHarness.eventually { model.list.state.value?.items.isEmpty == true }
  }

  @Test("should keep the library entry when its download can't be removed")
  func shouldKeepEntryWhenDownloadRemovalFails() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let model = LibraryModel(context: harness.context(onDevice: [package.novel], downloads: FailingDownloads()))
    model.filter = .all
    let observing = Task { await model.observeList() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.list.state.value?.items.count == 1 }
    let item = try #require(model.list.state.value?.items.first)

    await model.remove(item)

    #expect(model.failure?.detail == "reader_content.invalid_package")
    #expect(try await harness.library().reads.detail(of: package.novel) != nil)
    #expect(try await harness.content.hasContent(package.novel))
  }

  @Test("should leave the applied search alone when a newer keystroke cancels the search")
  func shouldIgnoreCancelledSearch() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = LibraryModel(context: harness.context())
    model.search = "salt"

    let search = Task { await model.runSearch() }
    search.cancel()
    await search.value

    #expect(model.appliedSearch.isEmpty)
    #expect(model.failure == nil)
    #expect(!model.isSearching)
  }

  @Test("should show only the novels whose title or author holds every search word")
  func shouldFilterByTitleAndAuthorWords() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    try await harness.add(try LibraryHarness.package())
    try await harness.add(try LibraryHarness.package(novel: "salt-road", title: "Salt Road", author: "Inés Okafor"))
    let model = LibraryModel(context: harness.context())
    model.filter = .all
    let observing = Task { await model.observeList() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.list.state.value?.items.count == 2 }

    model.search = "glass VALE"
    await model.runSearch()
    #expect(model.shownItems?.map(\.work.title) == ["The Glass Stair"])

    model.search = "ines"
    await model.runSearch()
    #expect(model.shownItems?.map(\.work.title) == ["Salt Road"])
  }
}
