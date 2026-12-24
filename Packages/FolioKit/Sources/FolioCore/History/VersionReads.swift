import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

/// A version as a list shows it.
public struct VersionSummary: Equatable, Sendable, Identifiable {
  public let id: VersionID
  public let page: PageID
  /// In milliseconds since 1970.
  public let createdAt: Int64
  /// Unknown for a reason only a newer build knows.
  public let reason: StoredChoice<VersionReason>
  /// Set for a version the owner named.
  public let name: String?
  /// The page's title then.
  public let title: String
  public let blockCount: Int
  public let attachmentCount: Int
  /// How much text the version is, its attachments left out.
  public let bytes: Int

  public var date: Date { Date(timeIntervalSince1970: Double(createdAt) / 1000) }
}

/// A page's versions, newest first. Observe `VersionList.kinds`.
public struct VersionList: Equatable, Sendable {
  public static let kinds: Set<FolioKind> = [.version]

  public let versions: [VersionSummary]

  public static func load(_ page: PageID, in reads: IndexReads) throws(FolioError) -> VersionList {
    VersionList(versions: try VersionSummary.fetch("WHERE owner = ? AND parent = '' ORDER BY rank DESC, key DESC", [page.text], in: reads))
  }
}

/// A version with its content, for a preview nothing can be changed in.
public struct VersionDetail: Equatable, Sendable {
  public let summary: VersionSummary
  public let snapshot: PageSnapshot
  /// Files it shows whose bytes this device does not hold.
  public let missingFiles: [FileReference]
}

extension VersionWrites {
  /// Reads a version's content, fetching it when it is only in the cloud.
  public func detail(_ version: VersionID) async throws(FolioError) -> VersionDetail {
    let (summary, record) = try await workspace.read { reads in
      guard let summary = try VersionSummary.fetch("WHERE key = ?", [version.ref.key.rawValue], in: reads).first, let record = try reads.record(VersionRecord.self, version.ref)
      else { throw FolioError.absent(version.ref) }
      return (summary, record)
    }
    let snapshot = try await storage.snapshot(of: record)
    return VersionDetail(summary: summary, snapshot: snapshot, missingFiles: try await workspace.missing(snapshot.files))
  }

  /// What was done to the page between the version and now, or between it and a later version.
  public func changes(since version: VersionID, until later: VersionID? = nil) async throws(FolioError) -> SnapshotDiff {
    let before = try await detail(version)
    if let later { return SnapshotDiff(from: before.snapshot, to: try await detail(later).snapshot) }
    let page = before.summary.page
    guard let now = try await workspace.read({ reads in try PageSnapshot.load(page, in: reads) }) else { throw .absent(page.ref) }
    return SnapshotDiff(from: before.snapshot, to: now)
  }
}

extension VersionSummary {
  /// Reads everything but the bodies, which only their lengths are taken of.
  static func fetch(_ clause: String, _ arguments: StatementArguments, in reads: IndexReads) throws(FolioError) -> [VersionSummary] {
    try reads.run { database in
      let rows = try Row.fetchCursor(
        database,
        sql: """
          SELECT key, owner, json_extract(members, '$.created_at') AS created_at, json_extract(members, '$.reason') AS reason, json_extract(members, '$.name') AS name,
            json_extract(members, '$.title') AS title, json_extract(members, '$.block_count') AS block_count, json_array_length(members, '$.attachments') AS attachment_count,
            CASE WHEN json_type(members, '$.body_blob') IS NULL THEN length(CAST(json_extract(members, '$.body') AS BLOB)) ELSE json_extract(members, '$.body') END AS bytes
          FROM \(IndexTable.name(of: .version)) \(clause)
          """, arguments: arguments)
      var summaries = [VersionSummary]()
      while let row = try rows.next() {
        guard let id = VersionID(row["key"] as String), let page = PageID(row["owner"] as String) else { continue }
        let bytes: Int? = row["bytes"]
        let attachments: Int? = row["attachment_count"]
        summaries.append(
          VersionSummary(
            id: id, page: page, createdAt: row["created_at"], reason: StoredChoice(rawValue: row["reason"]), name: row["name"], title: row["title"] ?? "",
            blockCount: row["block_count"] ?? 0, attachmentCount: attachments ?? 0, bytes: bytes ?? 0))
      }
      return summaries
    }
  }
}
