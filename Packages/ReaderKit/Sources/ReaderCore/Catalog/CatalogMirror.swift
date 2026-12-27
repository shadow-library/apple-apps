import Foundation
import GRDB
import ShadowReading
import ShadowStore

public struct CatalogMirrorState: Equatable, Sendable {
  public let index: CatalogIndex?
  public let indexValidator: CatalogValidator?
  public let shards: [CatalogPath: ContentDigest]
  public let updates: UpdatesFeed?
  public let updatesValidator: CatalogValidator?

  public static let empty = CatalogMirrorState(index: nil, indexValidator: nil, shards: [:], updates: nil, updatesValidator: nil)
}

public struct CatalogManifestCopy: Equatable, Sendable {
  public let manifest: NovelManifest
  public let validator: CatalogValidator?
}

public struct CatalogMirror: Sendable {
  private typealias Tables = CatalogMirrorTables

  private let store: VaultStore

  public init(store: VaultStore) {
    self.store = store
  }

  public func state(of source: UUID) async throws(CatalogError) -> CatalogMirrorState {
    try await read { database in
      guard try Tables.exist(in: database) else { return .empty }
      let row = try Row.fetchOne(
        database, sql: "SELECT index_json, index_validator, updates_json, updates_validator FROM \(Tables.source) WHERE source = ?", arguments: [source])
      let index = Self.decoded(CatalogIndex.self, row?["index_json"])
      let updates = Self.decoded(UpdatesFeed.self, row?["updates_json"])
      let shardRows = try Row.fetchAll(database, sql: "SELECT path, sha256 FROM \(Tables.shard) WHERE source = ?", arguments: [source])
      var shards = [CatalogPath: ContentDigest]()
      for shardRow in shardRows {
        guard let path = CatalogPath(shardRow["path"] ?? ""), let digest = ContentDigest(shardRow["sha256"] ?? "") else { continue }
        shards[path] = digest
      }
      return CatalogMirrorState(
        index: index, indexValidator: index == nil ? nil : Self.decoded(CatalogValidator.self, row?["index_validator"]), shards: shards, updates: updates,
        updatesValidator: updates == nil ? nil : Self.decoded(CatalogValidator.self, row?["updates_validator"]))
    }
  }

  /// Replaces only the rows `shard` listed before; other shards are untouched. A novel listed twice keeps its first entry.
  public func replaceShard(_ shard: CatalogIndex.Shard, with entries: [ShardEntry], source: UUID) async throws(CatalogError) {
    var seen = Set<NovelID>()
    let rows = try entries.filter { seen.insert($0.id).inserted }.map { entry throws(CatalogError) in try EntryRow(entry) }
    try await write { database in
      try Tables.create(in: database)
      try Self.dropShard(shard.path, source: source, in: database)
      try database.execute(
        sql: "INSERT INTO \(Tables.shard) (source, path, sha256) VALUES (?, ?, ?)", arguments: [source, shard.path.text, shard.sha256.hex])
      for row in rows {
        try database.execute(
          sql: """
            INSERT INTO \(Tables.entry) (
              source, shard, novel, updated_at, language, status, kind, chapters, words, sort_title, genre_list, tag_list, title, author, genres, tags,
              description, folded, entry
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
          arguments: [
            source, shard.path.text, row.novel, row.updatedAt, row.language, row.status, row.kind, row.chapters, row.words, row.sortTitle, row.genreList,
            row.tagList, row.title, row.author, row.genres, row.tags, row.description, row.folded, row.json,
          ])
      }
    }
  }

  /// Ends a refresh: drops the shards `index` no longer lists and saves the index with its validator, so the next refresh can be answered with a 304.
  public func saveIndex(_ index: CatalogIndex, validator: CatalogValidator?, source: UUID) async throws(CatalogError) {
    let json = try Self.text(index)
    let validatorText = try validator.map { validator throws(CatalogError) in try Self.text(validator) }
    try await write { database in
      try Tables.create(in: database)
      let mirrored = try String.fetchAll(database, sql: "SELECT path FROM \(Tables.shard) WHERE source = ?", arguments: [source]).compactMap(CatalogPath.init)
      for path in index.shardsToDrop(mirrored: mirrored) { try Self.dropShard(path, source: source, in: database) }
      try Self.ensureSourceRow(source, in: database)
      try database.execute(
        sql: "UPDATE \(Tables.source) SET index_json = ?, index_validator = ? WHERE source = ?", arguments: [json, validatorText, source])
    }
  }

  public func saveUpdates(_ feed: UpdatesFeed, validator: CatalogValidator?, source: UUID) async throws(CatalogError) {
    let json = try Self.text(feed)
    let validatorText = try validator.map { validator throws(CatalogError) in try Self.text(validator) }
    try await write { database in
      try Tables.create(in: database)
      try Self.ensureSourceRow(source, in: database)
      try database.execute(
        sql: "UPDATE \(Tables.source) SET updates_json = ?, updates_validator = ? WHERE source = ?", arguments: [json, validatorText, source])
    }
  }

  public func manifest(of novel: NovelID, source: UUID) async throws(CatalogError) -> CatalogManifestCopy? {
    try await read { database in
      guard try Tables.exist(in: database) else { return nil }
      let row = try Row.fetchOne(
        database, sql: "SELECT manifest, validator FROM \(Tables.manifest) WHERE source = ? AND novel = ?", arguments: [source, novel.text])
      guard let manifest = Self.decoded(NovelManifest.self, row?["manifest"]), manifest.id == novel else { return nil }
      return CatalogManifestCopy(manifest: manifest, validator: Self.decoded(CatalogValidator.self, row?["validator"]))
    }
  }

  public func saveManifest(_ manifest: NovelManifest, validator: CatalogValidator?, source: UUID) async throws(CatalogError) {
    let json = try Self.text(manifest)
    let validatorText = try validator.map { validator throws(CatalogError) in try Self.text(validator) }
    try await write { database in
      try Tables.create(in: database)
      try database.execute(
        sql: "INSERT OR REPLACE INTO \(Tables.manifest) (source, novel, validator, manifest) VALUES (?, ?, ?, ?)",
        arguments: [source, manifest.id.text, validatorText, json])
    }
  }

  public func forgetManifest(of novel: NovelID, source: UUID) async throws(CatalogError) {
    try await write { database in
      guard try database.tableExists(Tables.manifest) else { return }
      try database.execute(sql: "DELETE FROM \(Tables.manifest) WHERE source = ? AND novel = ?", arguments: [source, novel.text])
    }
  }

  public func entry(_ novel: NovelID, source: UUID) async throws(CatalogError) -> ShardEntry? {
    try await read { database in
      guard try database.tableExists(Tables.entry) else { return nil }
      let row = try Row.fetchOne(
        database, sql: "SELECT entry FROM \(Tables.entry) WHERE source = ? AND novel = ? ORDER BY shard LIMIT 1", arguments: [source, novel.text])
      return Self.decoded(ShardEntry.self, row?["entry"])
    }
  }

  /// One page of what matches, everything in the catalogs when the query asks for nothing.
  public func page(_ query: CatalogQuery) async throws(CatalogError) -> CatalogPage {
    let plan = CatalogSearchPlan(query)
    return try await read { database in
      guard try Tables.exist(in: database) else { return .empty }
      return try plan.page(in: database)
    }
  }

  public func facets(source: UUID? = nil) async throws(CatalogError) -> CatalogFacets {
    try await read { database in
      guard try Tables.exist(in: database) else { return .empty }
      return CatalogFacets(
        genres: try Self.counts(of: "genre_list", source: source, in: database), tags: try Self.counts(of: "tag_list", source: source, in: database),
        languages: try Self.languages(source: source, in: database))
    }
  }

  /// Clears everything mirrored for `source`; called in the write that removes the source.
  public static func forget(source: UUID, in database: Database) throws(StoreError) {
    do {
      try Tables.forget(source: source, in: database)
    } catch {
      throw StoreError.aborted(error)
    }
  }

  public func forget(source: UUID) async throws(CatalogError) {
    try await write { database in try Tables.forget(source: source, in: database) }
  }

  /// Clears every mirrored source not in `live`, such as one another device removed.
  public func forgetSources(keeping live: Set<UUID>) async throws(CatalogError) {
    try await write { database in
      for source in try Tables.sources(in: database).subtracting(live) { try Tables.forget(source: source, in: database) }
    }
  }

  private static func counts(of column: String, source: UUID?, in database: Database) throws -> [CatalogLabelCount] {
    let rows = try Row.fetchAll(
      database,
      sql: """
        SELECT l.value AS label, COUNT(*) AS count FROM \(Tables.entry) e, json_each(e.\(column)) l
        \(source == nil ? "" : "WHERE e.source = ?") GROUP BY l.value ORDER BY count DESC, label LIMIT ?
        """,
      arguments: (source.map { [$0] } ?? []) + [CatalogFacets.maximumLabels])
    return rows.map { CatalogLabelCount(label: $0["label"], count: $0["count"]) }
  }

  private static func languages(source: UUID?, in database: Database) throws -> [String] {
    try String.fetchAll(
      database,
      sql: "SELECT DISTINCT language FROM \(Tables.entry) WHERE language IS NOT NULL \(source == nil ? "" : "AND source = ?") ORDER BY language",
      arguments: source.map { [$0] } ?? [])
  }

  private static func dropShard(_ path: CatalogPath, source: UUID, in database: Database) throws {
    try database.execute(sql: "DELETE FROM \(Tables.entry) WHERE source = ? AND shard = ?", arguments: [source, path.text])
    try database.execute(sql: "DELETE FROM \(Tables.shard) WHERE source = ? AND path = ?", arguments: [source, path.text])
  }

  private static func ensureSourceRow(_ source: UUID, in database: Database) throws {
    try database.execute(sql: "INSERT OR IGNORE INTO \(Tables.source) (source) VALUES (?)", arguments: [source])
  }

  static func text(_ value: some Encodable) throws(CatalogError) -> String {
    String(decoding: try CatalogJSON.encode(value), as: UTF8.self)
  }

  static func decoded<Value: Decodable>(_ type: Value.Type, _ value: DatabaseValue?) -> Value? {
    guard let value, let text = String.fromDatabaseValue(value) else { return nil }
    return try? JSONDecoder().decode(type, from: Data(text.utf8))
  }

  private func read<T: Sendable>(_ body: @escaping @Sendable (Database) throws -> T) async throws(CatalogError) -> T {
    do {
      return try await store.read { transaction in try body(transaction.database) }
    } catch {
      throw CatalogError(storing: error)
    }
  }

  private func write(_ body: @escaping @Sendable (Database) throws -> Void) async throws(CatalogError) {
    do {
      try await store.write { transaction in try body(transaction.database) }
    } catch {
      throw CatalogError(storing: error)
    }
  }
}

public struct CatalogLabelCount: Equatable, Sendable {
  public let label: String
  public let count: Int

  public init(label: String, count: Int) {
    self.label = label
    self.count = count
  }
}

/// What the mirrored catalogs can be filtered by, most used first.
public struct CatalogFacets: Equatable, Sendable {
  public static let empty = CatalogFacets(genres: [], tags: [], languages: [])
  static let maximumLabels = 2_000

  public let genres: [CatalogLabelCount]
  public let tags: [CatalogLabelCount]
  public let languages: [String]

  public init(genres: [CatalogLabelCount], tags: [CatalogLabelCount], languages: [String]) {
    self.genres = genres
    self.tags = tags
    self.languages = languages
  }
}

struct EntryRow: Sendable {
  let novel: String
  let updatedAt: Int64?
  let language: String?
  let status: String?
  let kind: String
  let chapters: Int
  let words: Int?
  let sortTitle: String
  let genreList: String
  let tagList: String
  let title: String
  let author: String
  let genres: String
  let tags: String
  let description: String
  let folded: String
  let json: String

  init(_ entry: ShardEntry) throws(CatalogError) {
    novel = entry.id.text
    updatedAt = entry.updatedAtMillis
    language = entry.language?.lowercased()
    status = entry.status?.rawValue
    kind = entry.kind.rawValue
    chapters = entry.chapters
    words = entry.words
    let genres = entry.genres.map(\.rawValue)
    let tags = entry.tags.map(CatalogSearchPlan.label)
    genreList = try CatalogMirror.text(genres)
    tagList = try CatalogMirror.text(tags)
    title = entry.title.precomposedStringWithCanonicalMapping
    author = entry.author?.precomposedStringWithCanonicalMapping ?? ""
    sortTitle = CatalogSearchPlan.fold(title)
    self.genres = genres.joined(separator: " ")
    self.tags = tags.joined(separator: " ")
    description = entry.description?.precomposedStringWithCanonicalMapping ?? ""
    folded = CatalogSearchPlan.fold([title, author, self.genres, self.tags, description].joined(separator: "\n"))
    json = try CatalogMirror.text(entry)
  }
}
