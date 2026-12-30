import Foundation
import ReaderCore
import ShadowReading

nonisolated enum CatalogRecency: String, CaseIterable, Identifiable, Sendable {
  case week
  case month
  case year

  var id: Self { self }

  func sinceMillis(now: Date) -> Int64 {
    let days: Double =
      switch self {
      case .week: 7
      case .month: 30
      case .year: 365
      }
    return Int64((now.timeIntervalSince1970 - days * 24 * 60 * 60) * 1000)
  }
}

nonisolated enum CatalogLength: String, CaseIterable, Identifiable, Sendable {
  case short
  case medium
  case long

  var id: Self { self }

  var minimumChapters: Int? {
    switch self {
    case .short: nil
    case .medium: 50
    case .long: 201
    }
  }

  var maximumChapters: Int? {
    switch self {
    case .short: 49
    case .medium: 200
    case .long: nil
    }
  }
}

nonisolated struct CatalogFilters: Hashable, Sendable {
  static let statuses: [ReadingStatus] = [.ongoing, .completed, .hiatus]
  static let kinds: [ReadingKind] = [.text, .comic]

  var genres: [NovelGenre] = []
  var tags: [String] = []
  var status: ReadingStatus?
  var kind: ReadingKind?
  var length: CatalogLength?
  var language: String?
  var recency: CatalogRecency?
  var sort = CatalogSort.relevance

  var isEmpty: Bool { self == CatalogFilters() }

  /// Without words to match, the best match is the latest update, so only that one is offered.
  static func sorts(hasText: Bool) -> [CatalogSort] { hasText ? CatalogSort.allCases : CatalogSort.allCases.filter { $0 != .relevance } }

  func shownSort(hasText: Bool) -> CatalogSort { sort == .relevance && !hasText ? .updated : sort }

  mutating func choose(_ sort: CatalogSort, hasText: Bool) {
    self.sort = sort == .updated && !hasText ? .relevance : sort
  }

  func query(text: String, source: UUID? = nil, now: Date) -> CatalogQuery {
    CatalogQuery(
      text: text, source: source, genres: genres, tags: tags, language: language, status: status, kind: kind, minimumChapters: length?.minimumChapters,
      maximumChapters: length?.maximumChapters, updatedSinceMillis: recency?.sinceMillis(now: now), sort: sort, limit: CatalogQuery.maximumLimit)
  }
}
