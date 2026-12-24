import FolioCore
import Foundation

/// What the owner set beside the words: where to look, and what a page has to be.
nonisolated struct SearchChoices: Equatable {
  enum Age: String, CaseIterable, Identifiable {
    case any, today, week, month, year

    var id: Self { self }

    /// How many days count, today among them.
    private var days: Int? {
      switch self {
      case .any: nil
      case .today: 1
      case .week: 7
      case .month: 30
      case .year: 365
      }
    }

    /// When the first day that counts began, in milliseconds since 1970.
    func start(today: CivilDate, in zone: TimeZone) -> Int64? {
      days.map { Int64((today.adding(days: 1 - $0).date(in: zone).timeIntervalSince1970 * 1000).rounded(.down)) }
    }
  }

  /// The page to stay inside of; nil looks everywhere.
  var inside: PageSummary?
  var types: Set<SearchType> = []
  var tags: [TagID] = []
  var age = Age.any
  var titlesOnly = false
  var favoritesOnly = false
  var includesTrash = false
  var includesTemplates = false

  var scope: SearchScope { inside.map { .inside($0.id) } ?? .workspace }

  /// Whether anything but the place is set.
  var hasFilters: Bool {
    var plain = SearchChoices()
    plain.inside = inside
    return plain != self
  }

  mutating func clearFilters() { self = SearchChoices(inside: inside) }

  mutating func toggle(_ type: SearchType) { types.formSymmetricDifference([type]) }

  mutating func toggle(tag: TagID) {
    if let index = tags.firstIndex(of: tag) { tags.remove(at: index) } else { tags.append(tag) }
  }

  func chosenTags(in list: TagList?) -> [TagRecord] { tags.compactMap { id in list?.items.first { $0.id == id }?.tag } }

  /// A tag that was deleted or merged into another is on no page, and the list has no row to take it back with.
  mutating func forgetTags(missingFrom list: TagList) { tags = chosenTags(in: list).map(\.id) }

  /// `tags` are the names the chosen tags have now, since that is what a search compares.
  func query(_ text: String, tags: [String], today: CivilDate, in zone: TimeZone) -> SearchQuery {
    var filters = SearchFilters()
    filters.titlesOnly = titlesOnly
    // Every kind at once is no narrowing, and an empty text then lists nothing.
    filters.types = types.count == SearchType.allCases.count ? [] : types
    filters.tags = tags
    filters.favoritesOnly = favoritesOnly
    filters.editedSince = age.start(today: today, in: zone)
    filters.trash = includesTrash ? .with : .without
    filters.templates = includesTemplates ? .with : .without
    return SearchQuery(text, filters: filters)
  }
}

/// Something in the results that can be opened: a page, or a place on it.
nonisolated struct SearchTarget: Hashable, Identifiable {
  let page: PageID
  /// Nil for the page itself.
  let place: SearchMatch.Place?

  var id: String {
    switch place {
    case nil: page.text
    case .summary: "\(page.text)/summary"
    case .block(let block): "\(page.text)/\(block.text)"
    case .cell(let property, _): "\(page.text)/\(property.text)"
    }
  }

  var focus: FolioNavigator.BlockFocus? {
    guard case .block(let block) = place else { return nil }
    return FolioNavigator.BlockFocus(page: page, block: block)
  }

  static func all(in hits: [SearchHit]) -> [SearchTarget] {
    hits.flatMap { hit in [SearchTarget(page: hit.id, place: nil)] + hit.matches.map { SearchTarget(page: hit.id, place: $0.place) } }
  }
}

nonisolated extension SearchHit {
  /// Where it opens: a template's own page is shown as the template, and one inside it as itself.
  var destination: FolioPlace {
    guard case .template(let template) = standing, path.isEmpty else { return .page(id) }
    return .template(template)
  }
}
