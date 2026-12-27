import Foundation
import GRDB
import ShadowReading

public enum CatalogSort: String, CaseIterable, Sendable {
  case relevance
  case updated
  case title
  case chapters
  case words
}

/// A novel matches only when it has every genre and every tag asked for.
public struct CatalogQuery: Equatable, Sendable {
  public static let defaultLimit = 50
  public static let maximumLimit = 200
  static let maximumTerms = 16
  static let maximumTextBytes = 256

  public var text: String
  public var source: UUID?
  public var genres: [NovelGenre]
  public var tags: [String]
  public var language: String?
  public var status: ReadingStatus?
  public var kind: ReadingKind?
  public var minimumChapters: Int?
  public var maximumChapters: Int?
  public var updatedSinceMillis: Int64?
  public var sort: CatalogSort
  public var offset: Int
  public var limit: Int

  public init(
    text: String = "", source: UUID? = nil, genres: [NovelGenre] = [], tags: [String] = [], language: String? = nil, status: ReadingStatus? = nil,
    kind: ReadingKind? = nil, minimumChapters: Int? = nil, maximumChapters: Int? = nil, updatedSinceMillis: Int64? = nil, sort: CatalogSort = .relevance,
    offset: Int = 0, limit: Int = defaultLimit
  ) {
    self.text = text
    self.source = source
    self.genres = genres
    self.tags = tags
    self.language = language
    self.status = status
    self.kind = kind
    self.minimumChapters = minimumChapters
    self.maximumChapters = maximumChapters
    self.updatedSinceMillis = updatedSinceMillis
    self.sort = sort
    self.offset = offset
    self.limit = limit
  }

  static func clampedLimit(_ limit: Int) -> Int {
    min(max(limit, 1), maximumLimit)
  }
}

public struct CatalogSearchHit: Equatable, Sendable {
  public let source: UUID
  public let entry: ShardEntry
  /// FTS5's bm25, lower is better; zero when the query had no term long enough for the index.
  public let score: Double

  public init(source: UUID, entry: ShardEntry, score: Double) {
    self.source = source
    self.entry = entry
    self.score = score
  }
}

public struct CatalogPage: Equatable, Sendable {
  public static let empty = CatalogPage(hits: [], total: 0, nextOffset: nil)

  public let hits: [CatalogSearchHit]
  public let total: Int
  public let nextOffset: Int?

  public init(hits: [CatalogSearchHit], total: Int, nextOffset: Int?) {
    self.hits = hits
    self.total = total
    self.nextOffset = nextOffset
  }
}

/// The trigram tokenizer indexes three characters at a time, so a term of one or two characters (common in Chinese and Japanese) cannot be matched
/// through it; such a term is matched with `LIKE` against a case- and diacritic-folded copy of the searchable text instead.
struct CatalogSearchPlan: Sendable {
  /// A novel two shards list counts once, by the row ``CatalogMirror/entry(_:source:)`` reads.
  static let firstListing =
    "NOT EXISTS (SELECT 1 FROM \(CatalogMirrorTables.entry) o WHERE o.source = e.source AND o.novel = e.novel AND o.shard < e.shard)"
  private static let weights = "10.0, 5.0, 3.0, 3.0, 1.0"
  private static let indexedLength = 3

  private let query: CatalogQuery
  private let phrases: [String]
  private let shortTerms: [String]

  init(_ query: CatalogQuery) {
    self.query = query
    var text = query.text.precomposedStringWithCanonicalMapping
    while text.utf8.count > CatalogQuery.maximumTextBytes { text.removeLast() }
    let terms = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).prefix(CatalogQuery.maximumTerms).map(String.init)
    phrases = terms.filter { $0.unicodeScalars.count >= Self.indexedLength }.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    shortTerms = terms.filter { $0.unicodeScalars.count < Self.indexedLength }.map(Self.fold)
  }

  static func fold(_ text: String) -> String {
    text.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }

  static func label(_ text: String) -> String {
    text.precomposedStringWithCanonicalMapping.lowercased()
  }

  func page(in database: Database) throws -> CatalogPage {
    let selection = selection
    let total = try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM \(selection.from) WHERE \(selection.filter)", arguments: selection.arguments) ?? 0
    let (hits, read) = try hits(of: selection, in: database)
    let next = max(query.offset, 0) + read
    return CatalogPage(hits: hits, total: total, nextOffset: read > 0 && next < total ? next : nil)
  }

  private struct Selection {
    let from: String
    let filter: String
    let arguments: StatementArguments
  }

  private var selection: Selection {
    let (entry, search) = (CatalogMirrorTables.entry, CatalogMirrorTables.search)
    var clauses = [Self.firstListing]
    var arguments = StatementArguments()
    func require(_ clause: String, _ value: some DatabaseValueConvertible) {
      clauses.append(clause)
      arguments += [value]
    }
    if !phrases.isEmpty { require("\(search) MATCH ?", phrases.joined(separator: " ")) }
    for term in shortTerms { require("e.folded LIKE ? ESCAPE '\\'", "%" + Self.escapeLike(term) + "%") }
    if let source = query.source { require("e.source = ?", source) }
    for genre in query.genres { require("EXISTS (SELECT 1 FROM json_each(e.genre_list) WHERE value = ?)", genre.rawValue) }
    for tag in query.tags { require("EXISTS (SELECT 1 FROM json_each(e.tag_list) WHERE value = ?)", Self.label(tag)) }
    if let language = query.language?.lowercased() {
      clauses.append("(e.language = ? OR e.language LIKE ? ESCAPE '\\')")
      arguments += [language, Self.escapeLike(language) + "-%"]
    }
    if let status = query.status { require("e.status = ?", status.rawValue) }
    if let kind = query.kind { require("e.kind = ?", kind.rawValue) }
    if let minimum = query.minimumChapters { require("e.chapters >= ?", minimum) }
    if let maximum = query.maximumChapters { require("e.chapters <= ?", maximum) }
    if let since = query.updatedSinceMillis { require("e.updated_at >= ?", since) }
    let from = phrases.isEmpty ? "\(entry) e" : "\(search) JOIN \(entry) e ON e.id = \(search).rowid"
    return Selection(from: from, filter: clauses.joined(separator: " AND "), arguments: arguments)
  }

  private var order: String {
    let newest = "e.updated_at IS NULL, e.updated_at DESC, e.sort_title, e.id"
    return switch query.sort {
    case .relevance: "score, \(newest)"
    case .updated: newest
    case .title: "e.sort_title, e.id"
    case .chapters: "e.chapters DESC, \(newest)"
    case .words: "e.words IS NULL, e.words DESC, \(newest)"
    }
  }

  /// `read` counts the rows passed over as well, so a row that no longer decodes cannot make a page repeat.
  private func hits(of selection: Selection, in database: Database) throws -> (hits: [CatalogSearchHit], read: Int) {
    let score = phrases.isEmpty ? "0.0" : "bm25(\(CatalogMirrorTables.search), \(Self.weights))"
    let rows = try Row.fetchAll(
      database,
      sql: "SELECT e.source AS source, e.entry AS entry, \(score) AS score FROM \(selection.from) WHERE \(selection.filter) ORDER BY \(order) LIMIT ? OFFSET ?",
      arguments: selection.arguments + [CatalogQuery.clampedLimit(query.limit), max(query.offset, 0)])
    let hits = rows.compactMap { row -> CatalogSearchHit? in
      guard let source = try? row.decode(UUID.self, forColumn: "source"), let entry = CatalogMirror.decoded(ShardEntry.self, row["entry"]) else { return nil }
      return CatalogSearchHit(source: source, entry: entry, score: row["score"])
    }
    return (hits, rows.count)
  }

  private static func escapeLike(_ text: String) -> String {
    var escaped = ""
    for character in text {
      if character == "\\" || character == "%" || character == "_" { escaped.append("\\") }
      escaped.append(character)
    }
    return escaped
  }
}
