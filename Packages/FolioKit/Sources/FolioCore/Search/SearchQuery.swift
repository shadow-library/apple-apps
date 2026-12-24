import Foundation

/// What a page is, for asking for one kind only.
public enum SearchType: String, CaseIterable, Sendable, Hashable {
  case page
  case folder
  case database
  case row
}

/// Whether a search looks at pages it leaves out by itself.
public enum SearchInclusion: Sendable, Hashable {
  case without
  case with
  case only
}

/// What else a page has to be, set by the controls of a search screen or typed as `tag:name`, `type:database`, `in:title`, `in:trash`, `in:templates` and
/// `is:favorite`.
public struct SearchFilters: Sendable, Hashable {
  /// Finds words in titles only.
  public var titlesOnly = false
  /// Empty finds every type.
  public var types: Set<SearchType> = []
  /// Names of tags a page must have, all of them.
  public var tags: [String] = []
  public var excludedTags: [String] = []
  public var favoritesOnly = false
  /// The earliest time of the last edit, in milliseconds since 1970; nil finds pages of any age.
  public var editedSince: Int64?
  public var trash = SearchInclusion.without
  public var templates = SearchInclusion.without

  public init() {}

  var narrows: Bool { !types.isEmpty || !tags.isEmpty || !excludedTags.isEmpty || favoritesOnly || editedSince != nil || trash == .only || templates == .only }
}

/// What the owner typed, taken apart: words, “phrases in quotes”, `-words` to leave out, and filters. Everything that is no filter is looked for as it is, so no
/// character has a meaning of its own.
public struct SearchQuery: Sendable, Hashable {
  public static let maximumLength = 256
  public static let maximumTerms = 12

  /// Words and phrases that must all be somewhere on the page.
  public private(set) var terms: [String] = []
  public private(set) var excluded: [String] = []
  public var filters: SearchFilters

  /// `filters` are joined with those in the text.
  public init(_ text: String, filters: SearchFilters = SearchFilters()) {
    self.filters = filters
    var rest = Substring(text.precomposedStringWithCanonicalMapping.prefix(Self.maximumLength))
    while let token = SearchToken(&rest) {
      if let name = token.filter, apply(name, token.text, excluding: token.isExcluded) { continue }
      add(token.filter.map { "\($0):\(token.text)" } ?? token.text, excluding: token.isExcluded)
    }
  }

  /// Nothing to look for and nothing to list by.
  public var isEmpty: Bool { terms.isEmpty && excluded.isEmpty && !filters.narrows }

  private mutating func add(_ term: String, excluding: Bool) {
    let folded = SearchFolding.folded(term)
    guard !folded.isEmpty, terms.count + excluded.count < Self.maximumTerms, !(excluding ? excluded : terms).contains(where: { SearchFolding.folded($0) == folded }) else { return }
    if excluding { excluded.append(term) } else { terms.append(term) }
  }

  /// False when the value means nothing here, so that the words are looked for instead. A value still being typed asks for nothing yet.
  private mutating func apply(_ name: String, _ value: String, excluding: Bool) -> Bool {
    if name == "tag" {
      if !value.isEmpty { if excluding { filters.excludedTags.append(value) } else { filters.tags.append(value) } }
      return true
    }
    guard !value.isEmpty else { return true }
    let choices = Self.choices[name] ?? [:]
    let matches = Set(choices.filter { $0.key.hasPrefix(value.lowercased()) }.values)
    guard let choice = matches.first else { return false }
    guard matches.count == 1 else { return true }
    switch choice {
    case .type(let type) where excluding: filters.types = (filters.types.isEmpty ? Set(SearchType.allCases) : filters.types).subtracting([type])
    case .type(let type): filters.types.insert(type)
    case _ where excluding: return false
    case .title: filters.titlesOnly = true
    case .trash: filters.trash = .only
    case .templates: filters.templates = .only
    case .favorite: filters.favoritesOnly = true
    }
    return true
  }

  private enum Choice: Hashable {
    case type(SearchType)
    case title
    case trash
    case templates
    case favorite
  }

  private static let choices: [String: [String: Choice]] = [
    "type": ["page": .type(.page), "folder": .type(.folder), "database": .type(.database), "row": .type(.row)], "in": ["title": .title, "trash": .trash, "templates": .templates],
    "is": ["favorite": .favorite, "favourite": .favorite],
  ]

  static let filterNames: Set<String> = ["tag", "type", "in", "is"]
}

/// One word, phrase or filter at the front of a text.
private struct SearchToken {
  let text: String
  let filter: String?
  let isExcluded: Bool

  /// Keyboards turn straight quotes into curly ones, so each kind opens a phrase and any closes it.
  private static let quotes: Set<Character> = ["\"", "\u{201C}", "\u{201D}", "\u{201E}", "\u{00AB}", "\u{00BB}"]

  init?(_ rest: inout Substring) {
    rest = rest.drop(while: Self.isGap)
    guard let first = rest.first else { return nil }
    let excludes = first == "-" && rest.dropFirst().first.map { !Self.isGap($0) } ?? false
    if excludes { rest = rest.dropFirst() }
    isExcluded = excludes
    let name = rest.prefix { $0.isASCII && $0.isLetter }
    let known = name.lowercased()
    filter = SearchQuery.filterNames.contains(known) && rest.dropFirst(name.count).first == ":" ? known : nil
    if filter != nil { rest = rest.dropFirst(name.count + 1) }
    let content: Substring
    if let quote = rest.first, Self.quotes.contains(quote) {
      content = rest.dropFirst().prefix { !Self.quotes.contains($0) }
      rest = rest.dropFirst(content.count + 2)
    } else {
      content = rest.prefix { !Self.isGap($0) }
      rest = rest.dropFirst(content.count)
    }
    text = content.split(whereSeparator: Self.isGap).joined(separator: " ")
  }

  private static func isGap(_ character: Character) -> Bool { character.isWhitespace || character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control } }
}
