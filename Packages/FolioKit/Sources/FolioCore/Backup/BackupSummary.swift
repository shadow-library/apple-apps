import Foundation
import GRDB
import ShadowCore
import ShadowSync

/// What an archive holds, counted when it was made.
public struct BackupCounts: Sendable, Equatable {
  /// Pages and folders, without databases, rows, templates' pages and the trash.
  public var pages = 0
  public var databases = 0
  public var rows = 0
  /// Pages of any sort in the trash or inside one that is.
  public var trashed = 0
  public var blocks = 0
  public var templates = 0
  public var tags = 0
  public var versions = 0
  /// Replaced texts nobody has decided on yet.
  public var conflicts = 0

  public init() {}

  private static let members: [(name: String, path: any WritableKeyPath<BackupCounts, Int> & Sendable)] = [
    ("pages", \.pages), ("databases", \.databases), ("rows", \.rows), ("trashed", \.trashed), ("blocks", \.blocks), ("templates", \.templates), ("tags", \.tags),
    ("versions", \.versions), ("conflicts", \.conflicts),
  ]

  /// The counts are only what a file says, and sums of them are shown, so they stay far from where adding them up would overflow.
  static let maximum = 1_000_000_000

  init(stored: JSONValue) {
    for (name, path) in Self.members { self[keyPath: path] = min(max(stored[name].flatMap(Int.init(stored:)) ?? 0, 0), Self.maximum) }
  }

  var stored: JSONValue { .object(Dictionary(uniqueKeysWithValues: Self.members.map { ($0.name, self[keyPath: $0.path].stored) })) }

  init(_ forest: PageForest) {
    for page in forest.live {
      if page.variant == .database {
        databases += 1
      } else if case .database = page.place.container {
        rows += 1
      } else {
        pages += 1
      }
    }
    trashed = forest.trashed
  }

  init(in reads: IndexReads) throws(FolioError) {
    self.init(try PageForest(in: reads))
    let totals = try reads.run { database in
      func count(_ kind: FolioKind) throws -> Int { try Int.fetchOne(database, sql: "SELECT count(*) FROM \(IndexTable.name(of: kind))") ?? 0 }
      return (try count(.block), try count(.template), try count(.tag), try count(.version), try count(.conflict))
    }
    (blocks, templates, tags, versions, conflicts) = totals
  }
}

/// An attachment whose file is not in an archive or could not be put back. Its place in the page stays, showing the file as unavailable.
public struct MissingAttachment: Sendable, Hashable, Identifiable {
  public let id: BlobID
  /// Empty for a picture that never had a name, such as an icon.
  public let name: String

  public init(id: BlobID, name: String) {
    self.id = id
    self.name = name
  }
}

/// What an archive says about itself, for showing before anything is written.
public struct BackupSummary: Sendable, Equatable {
  public let created: Date
  public let appVersion: String
  /// Empty when the workspace has no name of its own.
  public let workspaceName: String
  public let counts: BackupCounts
  /// How many attachments are in the file.
  public let files: Int
  public let fileBytes: Int
  /// Attachments left out on purpose, which an automatic backup only lists.
  public let listed: Int
  /// Attachments that could not be found when the archive was made.
  public let missing: [MissingAttachment]
  /// Changes made with a newer version of the app that this archive could not take in.
  public let newerChanges: Int

  init(_ manifest: ArchiveManifest) {
    created = Date(timeIntervalSince1970: Double(manifest.created) / 1000)
    appVersion = manifest.appVersion
    workspaceName = manifest.workspaceName
    counts = manifest.counts
    let included = manifest.includedFiles
    files = included.count
    fileBytes = included.reduce(0) { $0 + ($1.bytes ?? 0) }
    listed = manifest.files.count { $0.state == .listed }
    missing = manifest.files.filter { $0.state == .missing }.map { MissingAttachment(id: $0.blob, name: $0.name) }
    newerChanges = manifest.newerChanges
  }
}

/// An archive that was written.
public struct BackupResult: Sendable, Equatable {
  public let url: URL
  public let bytes: Int
  public let summary: BackupSummary
}
