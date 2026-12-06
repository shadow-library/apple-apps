import Foundation
import Observation
import ReaderCore
import ShadowAppShell

struct LibraryListLoad: Hashable {
  let query: LibraryQuery
  let attempt: Int
}

@Observable
final class LibraryModel {
  static let searchDelay = Duration.milliseconds(150)

  var filter = LibraryFilter.reading
  var shelf: UUID?
  var search = ""
  var sort: LibrarySort { didSet { context.preferences.sort = sort } }
  var layout: LibraryLayout { didSet { context.preferences.layout = layout } }
  var removing: LibraryEntry?
  var managingShelves = false
  var failure: PresentedError?
  private(set) var appliedSearch = ""
  private(set) var attempt = 0
  let list = ReadObserver<LibraryList>()
  let everything = ReadObserver<LibraryList>()
  let continueReading = ReadObserver<ContinueReadingEntry?>()
  let shelves = ReadObserver<ShelfList>()
  @ObservationIgnored let context: LibraryContext

  init(context: LibraryContext) {
    self.context = context
    sort = context.preferences.sort
    layout = context.preferences.layout
  }

  /// A shelf deleted on another device stops narrowing the list rather than leaving it empty.
  var activeShelf: UUID? {
    guard let shelf, let list = shelves.state.value else { return shelf }
    return list.shelves.contains { $0.shelf.id == shelf } ? shelf : nil
  }

  var query: LibraryQuery { LibraryQuery(status: filter.status, shelf: activeShelf, sort: sort) }

  var listLoad: LibraryListLoad { LibraryListLoad(query: query, attempt: attempt) }

  var isSearching: Bool { !Self.trimmed(appliedSearch).isEmpty }

  var showsContinueReading: Bool { Self.trimmed(search).isEmpty && activeShelf == nil && (filter == .reading || filter == .all) }

  var shownItems: [LibraryEntry]? {
    guard let items = list.state.value?.items else { return nil }
    guard isSearching else { return items }
    return items.filter { LibraryTextMatch.matches(title: $0.work.title, author: $0.work.author, query: appliedSearch) }
  }

  var isLibraryEmpty: Bool { everything.state.value?.items.isEmpty == true }

  func observeList() async {
    let (reads, query) = (context.library.reads, query)
    await list.run { reads.observeList(query) }
  }

  func observeLibrary() async {
    let reads = context.library.reads
    async let everything: Void = everything.run { reads.observeList(LibraryQuery()) }
    async let continuing: Void = continueReading.run { reads.observeContinueReading() }
    async let shelves: Void = shelves.run { reads.observeShelves() }
    _ = await (everything, continuing, shelves)
  }

  func retry() { attempt += 1 }

  /// A newer keystroke cancels this call, which then leaves the applied search as it was.
  func runSearch() async {
    let text = search
    guard !Self.trimmed(text).isEmpty else {
      appliedSearch = ""
      return
    }
    do {
      try await Task.sleep(for: Self.searchDelay)
    } catch {
      return
    }
    guard !Task.isCancelled else { return }
    appliedSearch = text
  }

  func setStatus(_ status: LibraryStatus, of item: LibraryEntry) async {
    await perform { try await self.context.library.writes.setStatus(status, of: item.work.novel) }
  }

  func toggle(_ shelf: UUID, for item: LibraryEntry) async {
    let novel = item.work.novel
    if item.shelves.contains(shelf) {
      await perform { try await self.context.library.writes.remove(novel, fromShelf: shelf) }
    } else {
      await perform { try await self.context.library.writes.add(novel, toShelf: shelf) }
    }
  }

  /// The download goes first: a novel still in the library can always reach its download, one that has left it cannot.
  func remove(_ item: LibraryEntry) async {
    let novel = item.work.novel
    await perform {
      if try await self.context.content.hasContent(novel) { try await self.context.downloads.remove(novel) }
      self.context.covers?.forget(novel)
      try await self.context.library.writes.removeFromLibrary(novel)
    }
  }

  func dismissFailure() { failure = nil }

  private func perform(_ work: @escaping () async throws -> Void) async {
    do {
      try await work()
    } catch {
      failure = LibraryErrors.presented(error)
    }
  }

  private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
