/// Which pages are searched.
public enum SearchScope: Sendable, Hashable {
  case workspace
  /// A page and everything inside it, at any depth.
  case inside(PageID)
  /// The rows of one database, and not what is inside them.
  case rows(of: PageID)
}

/// A place on a page where the words were found.
public struct SearchMatch: Sendable, Hashable, Identifiable {
  public enum Place: Sendable, Hashable {
    case summary
    /// The block to open the page at.
    case block(BlockID)
    /// A row's value, with the name of its property while that is there.
    case cell(PropertyID, name: String?)
  }

  public let place: Place
  public let snippet: TextSnippet

  public var id: Place { place }
}

public struct SearchHit: Sendable, Hashable, Identifiable {
  public let page: PageSummary
  /// The title, with what was found in it marked.
  public let title: TextSnippet
  /// Where the page is, outermost first.
  public let path: [PageSummary]
  public let standing: PageStanding
  public let editedAt: Int64
  /// The best places in it; empty when the title alone, or a filter, matched.
  public let matches: [SearchMatch]

  public var id: PageID { page.id }
}

/// One page of what a search found.
public struct SearchResults: Sendable, Hashable {
  public static let none = SearchResults(hits: [], total: 0, offset: 0, isPartial: false)

  public let hits: [SearchHit]
  /// How many pages match, on this page of results and the others.
  public let total: Int
  public let offset: Int
  /// Set when there was more text than a search of very short words reads, so that some pages may be missing.
  public let isPartial: Bool

  /// Where the next page of results begins; nil after the last.
  public var nextOffset: Int? { offset + hits.count < total && !hits.isEmpty ? offset + hits.count : nil }
}
