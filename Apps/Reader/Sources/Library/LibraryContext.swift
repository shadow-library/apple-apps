import Foundation
import ReaderCore
import SwiftUI

struct LibraryContext {
  let library: ReaderLibrary
  let content: ContentReads
  let downloads: any DownloadRemoving
  let searchIndex: any SearchIndexMaintenance
  let fetcher: any ContentFetcher
  let importer: NovelImportModel
  let preferences: LibraryPreferences
  let covers: CoverRepository?

  var storage: StorageContext {
    StorageContext(reads: library.reads, content: content, downloads: downloads, searchIndex: searchIndex, covers: covers)
  }
}

extension LibraryContext {
  /// The download goes first: a novel still in the library can always reach its download, one that has left it cannot.
  func remove(_ novel: NovelID) async throws {
    if try await content.hasContent(novel) { try await downloads.remove(novel) }
    covers?.forget(novel)
    try await library.writes.removeFromLibrary(novel)
    _ = await downloads.releaseLogged()
  }

  func toggle(_ shelf: UUID, of item: LibraryEntry) async throws {
    if item.shelves.contains(shelf) {
      try await library.writes.remove(item.work.novel, fromShelf: shelf)
    } else {
      try await library.writes.add(item.work.novel, toShelf: shelf)
    }
  }
}

struct LibraryHooks {
  let openReader: (NovelID, ReadingAnchor?) -> Void
  var browseCatalog: (() -> Void)?
  var updates: LibraryUpdatesHook?
  var updateBanner: ((NovelID) -> AnyView)?
}

/// The count is a value: the app rebuilds the hooks when it changes, so the badge follows whatever the app observes.
struct LibraryUpdatesHook {
  let count: Int
  let show: () -> Void
}

nonisolated struct ContentOffer: Hashable, Sendable, Identifiable {
  let id: String
  let name: String
  let detail: String?
}

nonisolated protocol ContentFetcher: Sendable {
  func offers(for novel: NovelID) async -> [ContentOffer]
  func fetch(_ offer: ContentOffer, for novel: NovelID) async throws
  func genres(of novel: NovelID) async -> [NovelGenre]
}

extension ContentFetcher {
  nonisolated func genres(of novel: NovelID) async -> [NovelGenre] { [] }
}

nonisolated struct NoContentFetcher: ContentFetcher {
  func offers(for novel: NovelID) async -> [ContentOffer] { [] }

  func fetch(_ offer: ContentOffer, for novel: NovelID) async throws {}
}

enum LibraryFilter: String, CaseIterable, Identifiable {
  case reading
  case planned
  case finished
  case all

  var id: Self { self }

  var status: LibraryStatus? {
    switch self {
    case .reading: .reading
    case .planned: .planned
    case .finished: .finished
    case .all: nil
    }
  }
}

enum LibraryLayout: String, CaseIterable, Identifiable {
  case grid
  case list

  var id: Self { self }
}

struct LibraryPreferences {
  static let sortKey = "com.shadow.apps.reader.library.sort"
  static let layoutKey = "com.shadow.apps.reader.library.layout"

  let defaults: UserDefaults

  var sort: LibrarySort {
    get { defaults.string(forKey: Self.sortKey).flatMap(LibrarySort.init(rawValue:)) ?? .recent }
    nonmutating set { defaults.set(newValue.rawValue, forKey: Self.sortKey) }
  }

  var layout: LibraryLayout {
    get { defaults.string(forKey: Self.layoutKey).flatMap(LibraryLayout.init(rawValue:)) ?? .grid }
    nonmutating set { defaults.set(newValue.rawValue, forKey: Self.layoutKey) }
  }
}
