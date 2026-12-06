import Foundation
import GRDB

public struct CatalogQuery: Equatable, Sendable {
  public static let defaultLimit = 50
  public static let maximumLimit = 200
  static let maximumTerms = 16
  static let maximumTextBytes = 256

  public var text: String
  public var source: UUID?
  public var tag: String?
  public var language: String?
  public var updatedSinceMillis: Int64?
  public var limit: Int

  public init(text: String, source: UUID? = nil, tag: String? = nil, language: String? = nil, updatedSinceMillis: Int64? = nil, limit: Int = defaultLimit) {
    self.text = text
    self.source = source
    self.tag = tag
    self.language = language
    self.updatedSinceMillis = updatedSinceMillis
    self.limit = limit
  }

  static func clampedLimit(_ limit: Int) -> Int {
    min(max(limit, 1), maximumLimit)
  }
}

public enum CatalogBrowse: Equatable, Sendable {
  case recentlyUpdated
  case tag(String)
}

public struct CatalogSearchHit: Equatable, Sendable {
  public let source: UUID
  public let entry: ShardEntry
  /// FTS5's bm25, lower is better; zero when the query had no term long enough for the index.
  public let score: Double
}

/// The trigram tokenizer indexes three characters at a time, so a term of one or two characters (common in Chinese and Japanese) cannot be matched
/// through it; such a term is matched with `LIKE` against a case- and diacritic-folded copy of the searchable text instead.
struct CatalogSearchPlan: Sendable {
  private static let weights = "10.0, 5.0, 3.0, 1.0"
  private static let indexedLength = 3

  private let query: CatalogQuery
  private let browsing: Bool
  private let phrases: [String]
  private let shortTerms: [String]

  init(_ query: CatalogQuery, browsing: Bool = false) {
    self.query = query
    self.browsing = browsing
    var text = query.text.precomposedStringWithCanonicalMapping
    while text.utf8.count > CatalogQuery.maximumTextBytes { text.removeLast() }
    let terms = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).prefix(CatalogQuery.maximumTerms).map(String.init)
    phrases = terms.filter { $0.unicodeScalars.count >= Self.indexedLength }.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    shortTerms = terms.filter { $0.unicodeScalars.count < Self.indexedLength }.map(Self.fold)
  }

  var isMeaningful: Bool {
    browsing || !phrases.isEmpty || !shortTerms.isEmpty || query.tag != nil || query.language != nil || query.updatedSinceMillis != nil
  }

  static func fold(_ text: String) -> String {
    text.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }

  func run(in database: Database) throws -> [CatalogSearchHit] {
    var clauses = [String]()
    var arguments = StatementArguments()
    let usesIndex = !phrases.isEmpty
    if usesIndex {
      clauses.append("\(CatalogMirrorTables.search) MATCH ?")
      arguments += [phrases.joined(separator: " ")]
    }
    for term in shortTerms {
      clauses.append("e.folded LIKE ? ESCAPE '\\'")
      arguments += ["%" + Self.escapeLike(term) + "%"]
    }
    if let source = query.source {
      clauses.append("e.source = ?")
      arguments += [source]
    }
    if let tag = query.tag {
      clauses.append("EXISTS (SELECT 1 FROM json_each(e.tag_list) WHERE value = ?)")
      arguments += [tag.precomposedStringWithCanonicalMapping.lowercased()]
    }
    if let language = query.language?.lowercased() {
      clauses.append("(e.language = ? OR e.language LIKE ? ESCAPE '\\')")
      arguments += [language, Self.escapeLike(language) + "-%"]
    }
    if let since = query.updatedSinceMillis {
      clauses.append("e.updated_at >= ?")
      arguments += [since]
    }
    let limit = CatalogQuery.clampedLimit(query.limit)
    let score = usesIndex ? "bm25(\(CatalogMirrorTables.search), \(Self.weights))" : "0.0"
    let from =
      usesIndex
      ? "\(CatalogMirrorTables.search) JOIN \(CatalogMirrorTables.entry) e ON e.id = \(CatalogMirrorTables.search).rowid" : "\(CatalogMirrorTables.entry) e"
    let filter = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
    let sql = """
      SELECT e.source AS source, e.entry AS entry, \(score) AS score FROM \(from) \(filter)
      ORDER BY score, e.updated_at IS NULL, e.updated_at DESC, e.title LIMIT ?
      """
    arguments += [limit * 2]

    var seen = Set<String>()
    var hits = [CatalogSearchHit]()
    for row in try Row.fetchAll(database, sql: sql, arguments: arguments) {
      guard let source = try? row.decode(UUID.self, forColumn: "source"), let entry = CatalogMirror.decoded(ShardEntry.self, row["entry"]) else { continue }
      guard seen.insert(source.uuidString + "/" + entry.id.text).inserted else { continue }
      hits.append(CatalogSearchHit(source: source, entry: entry, score: row["score"]))
      if hits.count == limit { break }
    }
    return hits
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
