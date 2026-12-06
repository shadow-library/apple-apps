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

nonisolated enum LibraryTextMatch {
  private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

  static func matches(title: String, author: String?, query: String) -> Bool {
    let terms = query.split(whereSeparator: \.isWhitespace)
    guard !terms.isEmpty else { return true }
    let text = [title, author ?? ""].joined(separator: " ")
    return terms.allSatisfy { text.range(of: $0, options: options) != nil }
  }
}

nonisolated struct ContentOffer: Hashable, Sendable, Identifiable {
  let id: String
  let name: String
  let detail: String?
}

nonisolated protocol ContentFetcher: Sendable {
  func offers(for novel: NovelID) async -> [ContentOffer]
  func fetch(_ offer: ContentOffer, for novel: NovelID) async throws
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
