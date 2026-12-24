import Foundation
import GRDB
import ShadowStore

extension FolioError.Code {
  /// The task that searched was cancelled, as each keystroke cancels the search before it. Nothing is wrong and nothing is to be shown.
  public static let searchCancelled: Self = "folio.search.cancelled"
}

/// Finds pages by the words in their titles, summaries, blocks and cells. All the words have to be on one page, in any of its blocks. Titles come first, then what
/// matches best, then what was edited last.
public struct WorkspaceSearch: Sendable {
  public static let kinds: Set<FolioKind> = [.page, .block, .cell, .tag, .pageTag, .property, .template]
  public static let defaultLimit = 50
  public static let maximumLimit = 200

  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  public func search(
    _ query: SearchQuery, in scope: SearchScope = .workspace, offset: Int = 0, limit: Int = defaultLimit, matchesPerPage: Int = 3
  ) async throws(FolioError) -> SearchResults {
    do throws(FolioError) {
      return try await workspace.read { try Self.load(query, in: scope, offset: offset, limit: limit, matchesPerPage: matchesPerPage, from: $0) }
    } catch {
      throw Task.isCancelled ? FolioError(.searchCancelled, "The search was cancelled.", cause: error) : error
    }
  }

  public static func load(
    _ query: SearchQuery, in scope: SearchScope = .workspace, offset: Int = 0, limit: Int = defaultLimit, matchesPerPage: Int = 3, from reads: IndexReads
  ) throws(FolioError) -> SearchResults {
    guard !query.isEmpty else { return .none }
    var plan = SearchPlan(query, scope)
    try plan.findPages(in: reads)
    let ranked = try plan.ranked(in: reads)
    let offset = max(offset, 0)
    let shown = ranked.dropFirst(offset).prefix(min(max(limit, 1), maximumLimit))
    let matches = try plan.matches(on: shown.map(\.id), perPage: min(max(matchesPerPage, 0), 20), in: reads)
    let hits = shown.map { page in
      SearchHit(
        page: page.summary, title: TextSnippet(page.summary.title, terms: query.terms), path: plan.ancestry.path(of: page.id).map(\.summary),
        standing: plan.ancestry.standing(of: page.id), editedAt: page.editedAt, matches: matches[page.id] ?? [])
    }
    return SearchResults(hits: hits, total: ranked.count, offset: offset, isPartial: plan.isPartial)
  }
}

/// One search on its way: the words the index finds narrow the pages down, the filters narrow them further, and words too short for the index are looked for in
/// what is left.
private struct SearchPlan {
  /// How many texts are read for words the index cannot find.
  static let scanLimit = 60_000

  /// A row of the text table, the best having the highest score.
  private struct Found {
    let row: Int64
    let score: Double
  }

  let query: SearchQuery
  let scope: SearchScope
  private(set) var ancestry: PageAncestry
  private(set) var isPartial = false
  private var pages: [PageStub] = []
  /// Those whose content may be found. One that was deleted keeps its content for a while.
  private var templates: Set<TemplateID> = []
  private var rows: [PageID: [Found]] = [:]

  init(_ query: SearchQuery, _ scope: SearchScope) {
    self.query = query
    self.scope = scope
    ancestry = PageAncestry()
  }

  /// Which rows of the text table are looked at.
  private var words: String { query.filters.titlesOnly ? "words.field = 'title'" : "(words.field <> 'cell' OR \(ShownCells.clause(for: "words.source")))" }
  private var indexed: [String] { query.terms.filter(SearchFolding.isIndexed) }
  private var short: [String] { query.terms.filter { !SearchFolding.isIndexed($0) } }

  mutating func findPages(in reads: IndexReads) throws(FolioError) {
    let stubs = try indexed.isEmpty ? reads.stubs(scopeClause.sql, scopeClause.arguments) : reads.stubs(of: try pagesWithIndexedWords(in: reads))
    ancestry = try PageAncestry(completing: stubs, in: reads)
    if query.filters.templates != .without { templates = Set(try reads.templates().map(\.id)) }
    let hasTags = try tagFilter(in: reads)
    let excluded = try pagesWithExcludedWords(in: reads)
    pages = stubs.filter { isWanted($0) && hasTags($0.id) && !excluded.contains($0.id) }
    let banned = query.excluded.filter { !SearchFolding.isIndexed($0) }
    guard !pages.isEmpty, !short.isEmpty || !banned.isEmpty else { return }
    let found = try scan(for: short, in: reads)
    let left = try banned.isEmpty ? [] : Set(scan(for: banned, in: reads).flatMap { $0.value.keys })
    pages = pages.filter { page in !left.contains(page.id) && short.allSatisfy { found[$0]?[page.id] != nil } }
    for term in short { for page in pages { rows[page.id, default: []] += (found[term]?[page.id] ?? []).map { Found(row: $0, score: 0) } } }
  }

  /// Pages by how well their title matches, then by their best text in coarse steps, so that of two much alike the one edited last comes first.
  mutating func ranked(in reads: IndexReads) throws(FolioError) -> [PageStub] {
    try scoreRows(in: reads)
    let words = query.terms.map(SearchFolding.folded)
    let phrase = words.joined(separator: " ")
    let ranks = pages.map { page in
      (page, tier: Self.tier(of: page.summary.title, words, phrase), step: ((rows[page.id]?.map(\.score).max() ?? 0) * 2).rounded())
    }
    return ranks.sorted { first, second in
      if first.tier != second.tier { return first.tier < second.tier }
      return first.step == second.step ? PageStub.newestFirst(first.0, second.0) : first.step > second.step
    }.map(\.0)
  }

  func matches(on pages: [PageID], perPage: Int, in reads: IndexReads) throws(FolioError) -> [PageID: [SearchMatch]] {
    guard perPage > 0, !query.terms.isEmpty else { return [:] }
    var chosen = [Int64]()
    for page in pages {
      var seen = Set<Int64>()
      let best = (rows[page] ?? []).sorted { $0.score == $1.score ? $0.row < $1.row : $0.score > $1.score }.filter { seen.insert($0.row).inserted }
      // One more than asked for, since the title is among them and is shown by itself.
      chosen += best.prefix(perPage + 1).map(\.row)
    }
    guard !chosen.isEmpty else { return [:] }
    let texts = try reads.run { database in
      try Row.fetchAll(
        database, sql: "SELECT id, source, field, page, text FROM \(TextTable.name) WHERE field <> 'title' AND id IN (SELECT value FROM json_each(?))",
        arguments: ["[" + chosen.map(String.init).joined(separator: ",") + "]"])
    }
    let byID = Dictionary(texts.map { ($0["id"] as Int64, $0) }) { first, _ in first }
    let cells = try cellPlaces(texts.filter { $0["field"] == TextSource.cell.rawValue }.map { $0["source"] }, in: reads)
    var matches = [PageID: [SearchMatch]]()
    for row in chosen.compactMap({ byID[$0] }) {
      guard let page = PageID(row["page"] as String), matches[page]?.count ?? 0 < perPage else { continue }
      let source: String = row["source"]
      let place: SearchMatch.Place? =
        switch TextSource(rawValue: row["field"]) {
        case .summary: .summary
        case .block: BlockID(source).map { .block($0) }
        case .cell: cells[source]
        case .title, nil: nil
        }
      if let place { matches[page, default: []].append(SearchMatch(place: place, snippet: TextSnippet(row["text"], terms: query.terms))) }
    }
    return matches
  }

  // Each word is one quoted string and an argument, so that nothing the owner types is read as SQL or as the index's own syntax.

  private static func quoted(_ term: String) -> String { "\"" + term.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

  private var pagesWithWords: String {
    "SELECT words.page FROM \(TextTable.search) JOIN \(TextTable.name) AS words ON words.id = \(TextTable.search).rowid WHERE \(TextTable.search) MATCH ? AND \(words)"
  }

  private func pagesWithIndexedWords(in reads: IndexReads) throws(FolioError) -> [PageID] {
    let sql = indexed.map { _ in pagesWithWords }.joined(separator: " INTERSECT ")
    return try reads.run { database in try String.fetchAll(database, sql: sql, arguments: StatementArguments(indexed.map(Self.quoted))).compactMap { PageID($0) } }
  }

  private func pagesWithExcludedWords(in reads: IndexReads) throws(FolioError) -> Set<PageID> {
    let words = query.excluded.filter(SearchFolding.isIndexed).map(Self.quoted)
    guard !words.isEmpty else { return [] }
    return try reads.run { database in Set(try String.fetchSet(database, sql: pagesWithWords, arguments: [words.joined(separator: " OR ")]).compactMap { PageID($0) }) }
  }

  private mutating func scoreRows(in reads: IndexReads) throws(FolioError) {
    guard !indexed.isEmpty, !pages.isEmpty else { return }
    let wanted = Set(pages.map(\.id.text))
    let expression = indexed.map(Self.quoted).joined(separator: " OR ")
    let scored = try reads.run { database in
      let cursor = try Row.fetchCursor(
        database,
        sql: """
          SELECT words.id, words.page, bm25(\(TextTable.search)) FROM \(TextTable.search) JOIN \(TextTable.name) AS words ON words.id = \(TextTable.search).rowid
          WHERE \(TextTable.search) MATCH ? AND \(words)
          """, arguments: [expression])
      var scored = [String: [Found]]()
      while let row = try cursor.next() {
        let page: String = row[1]
        guard wanted.contains(page) else { continue }
        scored[page, default: []].append(Found(row: row[0], score: -(row[2] as Double)))
      }
      return scored
    }
    for (page, found) in scored { if let id = PageID(page) { rows[id, default: []] += found } }
  }

  /// The rows with each word, by page. SQLite leaves out the texts that are plain ASCII and surely do not have it; the others are compared here.
  private mutating func scan(for terms: [String], in reads: IndexReads) throws(FolioError) -> [String: [PageID: [Int64]]] {
    let wanted = Set(pages.map(\.id))
    let isNarrow = wanted.count <= 500
    var found = [String: [PageID: [Int64]]]()
    for term in terms {
      let pattern = "%" + term.replacing(/[\\%_]/) { "\\" + $0.output } + "%"
      let isASCII = term.utf8.allSatisfy { $0 < 0x80 }
      let sql = """
        SELECT words.id, words.page, words.text FROM \(TextTable.name) AS words
        WHERE (\(isASCII ? "words.text LIKE ? ESCAPE '\\' OR words.text GLOB '*[^ -~]*'" : "words.text GLOB '*[^ -~]*' AND ? <> ''")) AND \(words)
          \(isNarrow ? "AND words.page IN (SELECT value FROM json_each(?))" : "") ORDER BY words.id DESC LIMIT ?
        """
      let arguments: StatementArguments = isNarrow ? [pattern, KeyList.text(wanted), Self.scanLimit] : [pattern, Self.scanLimit]
      let (hits, count) = try reads.run { database in
        let cursor = try Row.fetchCursor(database, sql: sql, arguments: arguments)
        var hits = [PageID: [Int64]]()
        var count = 0
        while let row = try cursor.next() {
          count += 1
          guard let page = PageID(row[1] as String), wanted.contains(page), SearchFolding.contains(row[2], term) else { continue }
          hits[page, default: []].append(row[0])
        }
        return (hits, count)
      }
      found[term] = hits
      if count == Self.scanLimit { isPartial = true }
    }
    return found
  }

  private var scopeClause: (sql: String, arguments: StatementArguments) {
    guard case .rows(let database) = scope else { return ("", []) }
    return ("WHERE page.owner = ?", [ContainerKey.text(.database(database))])
  }

  private func isWanted(_ page: PageStub) -> Bool {
    let filters = query.filters
    let isInScope =
      switch scope {
      case .workspace: true
      case .inside(let id): page.id == id || ancestry.isInside(page.id, id)
      case .rows(let id): page.container == .database(id)
      }
    guard isInScope, !filters.favoritesOnly || page.favorite != nil, filters.editedSince.map({ page.editedAt >= $0 }) ?? true else { return false }
    switch ancestry.standing(of: page.id) {
    case .live: guard filters.trash != .only, filters.templates != .only else { return false }
    case .trashed: guard filters.trash == .only || filters.trash == .with && filters.templates != .only else { return false }
    case .template(let id): guard templates.contains(id), filters.templates == .only || filters.trash != .only else { return false }
    case .absent: return false
    }
    guard !filters.types.isEmpty else { return true }
    if page.summary.isRow { return filters.types.contains(.row) }
    switch page.summary.variant.known {
    case .page: return filters.types.contains(.page)
    case .folder: return filters.types.contains(.folder)
    case .database: return filters.types.contains(.database)
    case nil: return false
    }
  }

  private func tagFilter(in reads: IndexReads) throws(FolioError) -> (PageID) -> Bool {
    guard !query.filters.tags.isEmpty || !query.filters.excludedTags.isEmpty else { return { _ in true } }
    let tags = try reads.tags().map { (id: $0.id, name: TagName.folded($0.name)) }
    var wanted = [Set<PageID>]()
    for name in query.filters.tags { wanted.append(try reads.pages(withAnyOf: Self.tags(named: name, among: tags))) }
    var banned = Set<PageID>()
    for name in query.filters.excludedTags { banned.formUnion(try reads.pages(withAnyOf: Self.tags(named: name, among: tags))) }
    return { [wanted, banned] id in wanted.allSatisfy { $0.contains(id) } && !banned.contains(id) }
  }

  /// The tags of a name, or while there is none those that begin with it, so that a name still being typed finds something.
  private static func tags(named name: String, among tags: [(id: TagID, name: String)]) -> [TagID] {
    let folded = TagName.folded(name)
    guard !folded.isEmpty else { return [] }
    let exact = tags.filter { $0.name == folded }
    return (exact.isEmpty ? tags.filter { $0.name.hasPrefix(folded) } : exact).map(\.id)
  }

  /// 0 for the title itself, then one that begins with the words, has them all, has some, and has none.
  private static func tier(of title: String, _ words: [String], _ phrase: String) -> Int {
    guard !words.isEmpty else { return 0 }
    let title = SearchFolding.folded(title)
    if title == phrase { return 0 }
    if title.hasPrefix(phrase) { return 1 }
    let count = words.count { title.contains($0) }
    return count == words.count ? 2 : count > 0 ? 3 : 4
  }

  private func cellPlaces(_ keys: [String], in reads: IndexReads) throws(FolioError) -> [String: SearchMatch.Place] {
    guard !keys.isEmpty else { return [:] }
    let cells = try reads.fetch(CellRecord.self, "WHERE key IN (SELECT value FROM json_each(?))", [KeyList.text(keys)])
    let properties = try reads.fetch(PropertyRecord.self, "WHERE key IN (SELECT value FROM json_each(?))", [KeyList.text(Set(cells.map(\.property)))])
    let names = Dictionary(properties.map { ($0.id, $0.name) }) { first, _ in first }
    return Dictionary(cells.map { ($0.ref.key.rawValue, .cell($0.property, name: names[$0.property])) }) { first, _ in first }
  }
}

extension IndexReads {
  fileprivate func pages(withAnyOf tags: [TagID]) throws(FolioError) -> Set<PageID> {
    try run { database in
      let sql = "SELECT owner FROM \(IndexTable.name(of: .pageTag)) WHERE parent IN (SELECT value FROM json_each(?))"
      return Set(try String.fetchAll(database, sql: sql, arguments: [KeyList.text(tags)]).compactMap { PageID($0) })
    }
  }
}
