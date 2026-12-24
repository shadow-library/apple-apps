import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

/// Keeps, names and deletes a page's versions, and brings one back.
public struct VersionWrites: Sendable {
  /// How long after an automatic version no other is kept.
  public static let automaticInterval: Int64 = 10 * 60_000

  let workspace: FolioWorkspace
  let storage: SnapshotStorage

  /// `fetch` brings the content of a version that is only in the cloud to this device, as the sync runtime's `fetchBlob` does.
  public init(_ workspace: FolioWorkspace, fetch: (@Sendable (BlobID) async throws -> URL)? = nil) {
    self.workspace = workspace
    storage = SnapshotStorage(workspace: workspace, fetch: fetch)
  }

  /// Keeps the page as it is now, unless that is what its newest version holds. An automatic version is also left out soon after the last automatic one, and for
  /// a page that is still blank, so this can be called before the first edit, after every save and when a page closes. Nil when nothing was kept.
  @discardableResult
  public func snapshotIfNeeded(_ page: PageID, reason: VersionReason = .automatic) async throws(FolioError) -> VersionID? {
    let now = workspace.moment().millis
    let isAutomatic = reason == .automatic
    let (current, newest) = try await workspace.read { reads -> (PageSnapshot?, VersionStamp?) in
      if isAutomatic, let last = try VersionStamp.newest(of: page, reason: .automatic, in: reads), abs(now - last.createdAt) < Self.automaticInterval { return (nil, last) }
      guard let snapshot = try PageSnapshot.load(page, in: reads) else { throw FolioError.absent(page.ref) }
      return (snapshot, try VersionStamp.newest(of: page, in: reads))
    }
    guard let current, current.digest != newest?.digest, !isAutomatic || newest != nil || !current.isBlank else { return nil }
    let packed = try await storage.pack(current)
    return try await workspace.write { moment, transaction in
      // Another call may have kept the page meanwhile.
      guard try VersionStamp.newest(of: page, in: IndexReads(transaction))?.id == newest?.id else { return nil }
      return try Self.keep(packed, reason: reason, at: moment, in: &transaction)
    }
  }

  /// Keeps the page as it is now under a name, whether or not it changed.
  @discardableResult
  public func save(_ page: PageID, named name: String) async throws(FolioError) -> VersionID {
    let name = try Self.valid(name)
    guard let current = try await workspace.read({ reads in try PageSnapshot.load(page, in: reads) }) else { throw .absent(page.ref) }
    let packed = try await storage.pack(current)
    return try await workspace.write { moment, transaction in try Self.keep(packed, reason: .named, name: name, at: moment, in: &transaction) }
  }

  /// Names a version, which keeps it for good. It becomes a version of its own under an id both devices naming it agree on, and the one it was goes: a device
  /// that thins that one out meanwhile takes nothing from the named one. Returns the id it has now.
  @discardableResult
  public func name(_ version: VersionID, _ name: String) async throws(FolioError) -> VersionID {
    let name = try Self.valid(name)
    return try await workspace.write { _, transaction in
      let original = try VersionRecord.present(version, in: transaction)
      guard original.reason != .named else {
        try VersionRecord.edit(version, in: &transaction) { $0.name = name }
        return version
      }
      let id = Self.named(version)
      switch try VersionRecord.read(id, in: transaction) {
      case .absent:
        try VersionRecord(
          id: id, page: original.page, createdAt: original.createdAt, reason: .named, name: name, title: original.title, digest: original.digest, blockCount: original.blockCount,
          attachments: original.attachments, body: original.body, blobBytes: original.blobBytes
        ).create(in: &transaction)
      case .readable: try VersionRecord.edit(id, in: &transaction) { $0.name = name }
      case .purged, .unreadable:
        try VersionRecord.edit(version, in: &transaction) { $0.name = name }
        return version
      }
      try VersionRecord.purge(version.ref, in: &transaction)
      return id
    }
  }

  /// Deletes versions for good. One that is gone already is passed over.
  public func delete(_ versions: [VersionID]) async throws(FolioError) {
    _ = try await purge(versions)
  }

  static func keep(
    _ packed: PackedSnapshot, reason: VersionReason, name: String? = nil, at moment: EditMoment, in transaction: inout WriteTransaction
  ) throws(FolioError) -> VersionID {
    // Throws when the page was deleted for good since it was read, which would leave the version behind.
    _ = try PageRecord.present(packed.snapshot.blocks.page, in: transaction)
    let id: VersionID = moment.newID()
    try packed.record(id, reason: reason, name: name, at: moment.millis).create(in: &transaction)
    return id
  }

  func purge(_ versions: [VersionID]) async throws(FolioError) -> Int {
    var count = 0
    for start in stride(from: 0, to: versions.count, by: Self.purgeBatch) {
      let batch = versions[start..<min(start + Self.purgeBatch, versions.count)]
      count += try await workspace.write { _, transaction in
        var purged = 0
        for id in batch {
          switch try VersionRecord.read(id, in: transaction) {
          case .absent, .purged: continue
          case .readable, .unreadable:
            try VersionRecord.purge(id.ref, in: &transaction)
            purged += 1
          }
        }
        return purged
      }
    }
    return count
  }

  private static let purgeBatch = 200

  private static func named(_ version: VersionID) -> VersionID { VersionID(derivedID("\(FolioCore.identifier).named-version", version.text)) }

  private static func valid(_ name: String) throws(FolioError) -> String {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw .versionNameEmpty }
    return name
  }
}

/// What a version says about itself without its body, which can be long.
struct VersionStamp: Sendable {
  let id: VersionID
  let createdAt: Int64
  let digest: String

  static func newest(of page: PageID, reason: VersionReason? = nil, in reads: IndexReads) throws(FolioError) -> VersionStamp? {
    let clause = reason == nil ? "" : "AND json_extract(members, '$.reason') = ?"
    return try reads.run { database in
      let row = try Row.fetchOne(
        database,
        sql: """
          SELECT key, json_extract(members, '$.created_at') AS created_at, json_extract(members, '$.digest') AS digest FROM \(IndexTable.name(of: .version))
          WHERE owner = ? AND parent = '' \(clause) ORDER BY rank DESC, key DESC LIMIT 1
          """, arguments: StatementArguments([page.text] + (reason.map { [$0.rawValue] } ?? [])))
      guard let row, let id = VersionID(row["key"] as String) else { return nil }
      return VersionStamp(id: id, createdAt: row["created_at"], digest: row["digest"])
    }
  }
}
