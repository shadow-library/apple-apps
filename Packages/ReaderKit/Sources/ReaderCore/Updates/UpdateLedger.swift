import Foundation
import GRDB
import ShadowStore

/// This device's record of update checks, never synced. Per source: the last check, the feed instant it covered and the current run of failed checks.
/// Per followed novel: its last failure, the last update applied here, the revision a check last reported, the revisions this catalog has named, the
/// revision the last plan aimed at with the stored revision it was made against, the feed instant at which a check first saw the stored revision, and
/// the image digests that could not be used.
enum UpdateTables {
  static let source = "rd_local_update_source"
  static let work = "rd_local_update_work"

  private static let definitions = [
    """
    CREATE TABLE IF NOT EXISTS rd_local_update_source (
      source BLOB NOT NULL PRIMARY KEY, checked_at INTEGER, checked_through INTEGER, failure TEXT, failed_at INTEGER, failures INTEGER NOT NULL DEFAULT 0
    ) STRICT, WITHOUT ROWID
    """,
    """
    CREATE TABLE IF NOT EXISTS rd_local_update_work (
      source BLOB NOT NULL, novel TEXT NOT NULL, failure TEXT, failed_at INTEGER, applied_at INTEGER, reported_revision TEXT,
      known_revisions TEXT NOT NULL DEFAULT '[]', planned_revision TEXT, planned_from TEXT, planned_replaces INTEGER NOT NULL DEFAULT 0,
      sighted INTEGER NOT NULL DEFAULT 0, sighted_revision TEXT, sighted_through INTEGER, skipped_images TEXT NOT NULL DEFAULT '[]', PRIMARY KEY (source, novel)
    ) STRICT, WITHOUT ROWID
    """,
  ]

  static func create(in database: Database) throws {
    for definition in definitions { try database.execute(sql: definition) }
  }

  static func forget(source id: UUID, in database: Database) throws {
    for table in [work, source] where try database.tableExists(table) {
      try database.execute(sql: "DELETE FROM \(table) WHERE source = ?", arguments: [id])
    }
  }

  static func sources(in database: Database) throws -> Set<UUID> {
    var sources = Set<UUID>()
    for table in [work, source] where try database.tableExists(table) {
      sources.formUnion(try UUID.fetchAll(database, sql: "SELECT DISTINCT source FROM \(table)"))
    }
    return sources
  }
}

struct WorkKey: Hashable, Sendable {
  let source: UUID
  let novel: NovelID
}

/// A plan aims at `revision`, made against the stored revision `from` (nil when nothing was stored); `replaces` says the check judged `from` safe to
/// replace, so the plan is offered.
struct LedgerPlan: Sendable, Equatable {
  let revision: String
  let from: String?
  let replaces: Bool

  /// Whether this plan was checked against `stored`, either as the revision it was made against or as the one it aims at.
  func verifies(_ stored: String?) -> Bool {
    from == stored || revision == stored
  }
}

/// The stored revision a check first saw and the feed's newest instant then: a later change in the feed is newer than that revision.
struct StoredSighting: Sendable, Equatable {
  let revision: String?
  let through: Int64?
}

struct WorkLedgerRow: Sendable, Equatable {
  static let knownLimit = 64

  var failure: String?
  var failedAt: Date?
  var appliedAt: Date?
  var reportedRevision: String?
  var known: [String] = []
  var plan: LedgerPlan?
  var sighting: StoredSighting?
  var skippedImages: Set<ContentDigest> = []

  static let empty = WorkLedgerRow()

  func knows(_ revision: String?) -> Bool {
    guard let revision else { return true }
    return known.contains(revision)
  }
}

struct WorkCheckResult: Sendable {
  let novel: NovelID
  let failure: String?
}

struct UpdateLedgerSnapshot: Sendable, Equatable {
  let sources: [UUID: UpdateSourceStatus]
  let works: [WorkKey: WorkLedgerRow]

  static let empty = UpdateLedgerSnapshot(sources: [:], works: [:])

  func row(_ source: UUID, _ novel: NovelID) -> WorkLedgerRow {
    works[WorkKey(source: source, novel: novel)] ?? .empty
  }
}

struct UpdateLedger: Sendable {
  private typealias Tables = UpdateTables

  let store: VaultStore

  func snapshot() async throws(UpdateError) -> UpdateLedgerSnapshot {
    try await read { database in try Self.snapshot(in: database) }
  }

  static func snapshot(in database: Database) throws -> UpdateLedgerSnapshot {
    var sources = [UUID: UpdateSourceStatus]()
    if try database.tableExists(Tables.source) {
      for row in try Row.fetchAll(database, sql: "SELECT * FROM \(Tables.source)") {
        let status = UpdateSourceStatus(
          source: row["source"], checkedAt: date(row["checked_at"]), checkedThrough: row["checked_through"], failureCode: row["failure"],
          failedAt: date(row["failed_at"]), consecutiveFailures: row["failures"])
        sources[status.source] = status
      }
    }
    var works = [WorkKey: WorkLedgerRow]()
    if try database.tableExists(Tables.work) {
      for row in try Row.fetchAll(database, sql: "SELECT * FROM \(Tables.work)") {
        guard let novel = NovelID(row["novel"] ?? "") else { continue }
        works[WorkKey(source: row["source"], novel: novel)] = workRow(row)
      }
    }
    return UpdateLedgerSnapshot(sources: sources, works: works)
  }

  /// Ends one source's check in one write. `checkedThrough` is nil when a planned fetch failed, which keeps the stored instant; the novels returned are
  /// the ones whose reported revision no earlier check reported.
  func finishCheck(
    source: UUID, at now: Date, checkedThrough: Int64?, results: [WorkCheckResult], seen: [NovelID: [String]], plans: [NovelID: LedgerPlan],
    sightings: [NovelID: StoredSighting], reporting revisions: [NovelID: String]
  ) async throws(UpdateError) -> Set<NovelID> {
    let millis = now.epochMillis
    return try await write { database in
      try Tables.create(in: database)
      try database.execute(
        sql: """
          INSERT INTO \(Tables.source) (source, checked_at, checked_through) VALUES (?, ?, ?)
          ON CONFLICT (source) DO UPDATE SET checked_at = excluded.checked_at, checked_through = COALESCE(excluded.checked_through, checked_through),
            failure = NULL, failed_at = NULL, failures = 0
          """,
        arguments: [source, millis, checkedThrough])
      for result in results {
        try Self.update(source: source, novel: result.novel, in: database) { row in
          row.failure = result.failure
          row.failedAt = result.failure == nil ? nil : now
        }
      }
      for (novel, revisions) in seen where !revisions.isEmpty {
        try Self.update(source: source, novel: novel, in: database) { row in row.known = Self.merged(row.known, revisions) }
      }
      for (novel, plan) in plans {
        try Self.update(source: source, novel: novel, in: database) { row in row.plan = plan }
      }
      for (novel, sighting) in sightings {
        try Self.update(source: source, novel: novel, in: database) { row in
          if row.sighting?.revision != sighting.revision || row.sighting == nil { row.sighting = sighting }
        }
      }
      var fresh = Set<NovelID>()
      for (novel, revision) in revisions {
        try Self.update(source: source, novel: novel, in: database) { row in
          guard row.reportedRevision != revision else { return }
          fresh.insert(novel)
          row.reportedRevision = revision
        }
      }
      return fresh
    }
  }

  func recordSourceFailure(_ source: UUID, code: String, at now: Date) async throws(UpdateError) {
    try await write { database in
      try Tables.create(in: database)
      try database.execute(
        sql: """
          INSERT INTO \(Tables.source) (source, failure, failed_at, failures) VALUES (?, ?, ?, 1)
          ON CONFLICT (source) DO UPDATE SET failure = excluded.failure, failed_at = excluded.failed_at, failures = failures + 1
          """,
        arguments: [source, code, now.epochMillis])
    }
  }

  /// A manifest fetched on request: the catalog named its revision, and the updates list plans from it until the stored revision changes.
  func recordPlan(source: UUID, novel: NovelID, plan: LedgerPlan) async throws(UpdateError) {
    try await write { database in
      try Tables.create(in: database)
      try Self.update(source: source, novel: novel, in: database) { row in
        row.plan = plan
        row.known = Self.merged(row.known, [plan.revision])
      }
    }
  }

  /// A novel that is not followed is never checked, so it keeps no plan to call it up to date by once it is followed.
  func recordApplied(source: UUID, novel: NovelID, revision: String, isFollowed: Bool, skipped: Set<ContentDigest>, at now: Date) async throws(UpdateError) {
    try await write { database in
      try Tables.create(in: database)
      try Self.update(source: source, novel: novel, in: database) { row in
        row.failure = nil
        row.failedAt = nil
        row.appliedAt = now
        row.reportedRevision = revision
        row.plan = isFollowed ? LedgerPlan(revision: revision, from: revision, replaces: true) : nil
        row.known = Self.merged(row.known, [revision])
        row.skippedImages.formUnion(skipped)
      }
    }
  }

  func recordFailure(source: UUID, novel: NovelID, code: String, at now: Date) async throws(UpdateError) {
    try await write { database in
      try Tables.create(in: database)
      try Self.update(source: source, novel: novel, in: database) { row in
        row.failure = code
        row.failedAt = now
      }
    }
  }

  func prune(keeping live: Set<WorkKey>, running: Set<NovelID>) async throws(UpdateError) {
    try await write { database in
      guard try database.tableExists(Tables.work) else { return }
      for row in try Row.fetchAll(database, sql: "SELECT source, novel FROM \(Tables.work)") {
        let source: UUID = row["source"]
        let novel: String = row["novel"]
        if let id = NovelID(novel), live.contains(WorkKey(source: source, novel: id)) || running.contains(id) { continue }
        try database.execute(sql: "DELETE FROM \(Tables.work) WHERE source = ? AND novel = ?", arguments: [source, novel])
      }
    }
  }

  func forget(source: UUID) async throws(UpdateError) {
    try await write { database in try Tables.forget(source: source, in: database) }
  }

  func forget(novel: NovelID) async throws(UpdateError) {
    try await write { database in
      guard try database.tableExists(Tables.work) else { return }
      try database.execute(sql: "DELETE FROM \(Tables.work) WHERE novel = ?", arguments: [novel.text])
    }
  }

  func forgetSources(keeping live: Set<UUID>) async throws(UpdateError) {
    try await write { database in
      for source in try Tables.sources(in: database).subtracting(live) { try Tables.forget(source: source, in: database) }
    }
  }

  private static func update(source: UUID, novel: NovelID, in database: Database, _ change: (inout WorkLedgerRow) -> Void) throws {
    let existing = try Row.fetchOne(database, sql: "SELECT * FROM \(Tables.work) WHERE source = ? AND novel = ?", arguments: [source, novel.text])
    var row = existing.map(workRow) ?? .empty
    let before = row
    change(&row)
    guard existing == nil || row != before else { return }
    try database.execute(
      sql: """
        INSERT OR REPLACE INTO \(Tables.work)
          (source, novel, failure, failed_at, applied_at, reported_revision, known_revisions, planned_revision, planned_from, planned_replaces, sighted,
           sighted_revision, sighted_through, skipped_images)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
      arguments: [
        source, novel.text, row.failure, row.failedAt?.epochMillis, row.appliedAt?.epochMillis, row.reportedRevision, json(row.known), row.plan?.revision,
        row.plan?.from, row.plan?.replaces ?? false, row.sighting != nil, row.sighting?.revision, row.sighting?.through, json(row.skippedImages.map(\.hex).sorted()),
      ])
  }

  private static func workRow(_ row: Row) -> WorkLedgerRow {
    let planned: String? = row["planned_revision"]
    let from: String? = row["planned_from"]
    return WorkLedgerRow(
      failure: row["failure"], failedAt: date(row["failed_at"]), appliedAt: date(row["applied_at"]), reportedRevision: row["reported_revision"],
      known: strings(row["known_revisions"]), plan: planned.map { LedgerPlan(revision: $0, from: from, replaces: row["planned_replaces"]) },
      sighting: row["sighted"] ? StoredSighting(revision: row["sighted_revision"], through: row["sighted_through"]) : nil,
      skippedImages: Set(strings(row["skipped_images"]).compactMap(ContentDigest.init)))
  }

  private static func merged(_ known: [String], _ revisions: [String]) -> [String] {
    var merged = known.filter { !revisions.contains($0) } + revisions.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    if merged.count > WorkLedgerRow.knownLimit { merged.removeFirst(merged.count - WorkLedgerRow.knownLimit) }
    return merged
  }

  private static func json(_ strings: [String]) -> String {
    (try? JSONEncoder().encode(strings)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
  }

  private static func strings(_ text: String?) -> [String] {
    guard let text, let strings = try? JSONDecoder().decode([String].self, from: Data(text.utf8)) else { return [] }
    return strings
  }

  private static func date(_ millis: Int64?) -> Date? {
    millis.map { Date(timeIntervalSince1970: Double($0) / 1_000) }
  }

  private func read<T: Sendable>(_ body: @escaping @Sendable (Database) throws -> T) async throws(UpdateError) -> T {
    do {
      return try await store.read { transaction in try body(transaction.database) }
    } catch {
      throw UpdateError(storing: error)
    }
  }

  @discardableResult
  private func write<T: Sendable>(_ body: @escaping @Sendable (Database) throws -> T) async throws(UpdateError) -> T {
    do {
      return try await store.write { transaction in try body(transaction.database) }
    } catch {
      throw UpdateError(storing: error)
    }
  }
}
