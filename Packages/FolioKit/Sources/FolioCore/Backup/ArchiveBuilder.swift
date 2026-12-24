import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

/// Writes an archive beside the place it is meant for and moves it there once it is whole, so that a stop at any moment leaves what was there before.
struct ArchiveBuilder: Sendable {
  static let partBytes = 4 * 1024 * 1024
  /// What a reader takes in records before they are unpacked; more would not fit in memory when they are put back.
  static let maximumRecordBytes = 2 * 1024 * 1024 * 1024

  static let partialPrefix = ".folio-partial-"

  private let destination: URL
  private let partial: URL
  private let limits: ZipLimits
  private var zip: ZipWriter
  private var parts = [ArchiveManifest.Part]()
  private var files = [ArchiveManifest.File]()
  private var recordBytes = 0
  private var mentions = AttachmentMentions()

  /// The marker keeps two archives written to one place at the same time out of each other's way.
  init(_ destination: URL, marker: String, limits: ZipLimits = .standard) throws(FolioError) {
    self.destination = destination
    self.limits = limits
    partial = destination.deletingLastPathComponent().appending(path: Self.partialPrefix + marker, directoryHint: .notDirectory)
    zip = try ZipWriter(creating: partial, limits: limits)
  }

  /// Adds every record of a workspace, removed ones too.
  mutating func addRecords(in transaction: ReadTransaction, _ progress: BackupProgressHandler) throws {
    for (index, kind) in FolioKind.allCases.enumerated() {
      try Task.checkCancellation()
      for section in try EntityArchive.kinds(of: [FolioSchemaRules.schema(of: kind)], in: transaction, including: { _, _ in true }) { try add(section, of: kind) }
      progress(BackupProgress(.records, index + 1, of: FolioKind.allCases.count))
    }
  }

  private mutating func add(_ section: ArchivedKind, of kind: FolioKind) throws(FolioError) {
    var entries = [Data]()
    var bytes = 0
    for entry in section.entries {
      if let fields = entry.fields { mentions.scan(fields) }
      let encoded = ArchiveRecords.encode(entry)
      if bytes + encoded.count > Self.partBytes, !entries.isEmpty {
        try addPart(entries, of: section, kind)
        (entries, bytes) = ([], 0)
      }
      entries.append(encoded)
      bytes += encoded.count
    }
    if !entries.isEmpty { try addPart(entries, of: section, kind) }
  }

  private mutating func addPart(_ entries: [Data], of section: ArchivedKind, _ kind: FolioKind) throws(FolioError) {
    let content = ArchiveRecords.join(entries, of: section)
    recordBytes += content.count
    guard recordBytes <= Self.maximumRecordBytes else { throw FolioError(.backupTooLarge, "The workspace holds more text than a backup takes.") }
    let part = ArchiveManifest.Part(name: ArchiveManifest.partName(parts.count + 1), kind: kind, entries: entries.count, bytes: content.count, digest: sha256Hex(content))
    try zip.add(content, as: part.name)
    parts.append(part)
  }

  /// Adds the file of every attachment the records name, or only lists them. One that cannot be had is listed as missing.
  mutating func addFiles(_ state: ArchiveManifest.File.State, from blobs: VaultBlobs?, _ source: inout AttachmentFinder, _ progress: BackupProgressHandler) async throws {
    var named = mentions.declared
    let guessed = mentions.possible.subtracting(named.keys)
    if let blobs, !guessed.isEmpty { for blob in try await blobs.held(among: guessed) { named[blob] = "" } }
    let ordered = named.sorted { $0.key < $1.key }
    var sizes = [BlobID: Int]()
    for (blob, _) in ordered { sizes[blob] = try await blobs?.localURL(of: blob).flatMap(AttachmentFinder.size) }
    guard state != .included || sizes.values.reduce(0, +) <= limits.bytes else {
      throw FolioError(.backupTooLarge, "The attachments are larger than the \(limits.bytes) bytes an archive holds.")
    }
    for (index, (blob, name)) in ordered.enumerated() {
      try Task.checkCancellation()
      var file = ArchiveManifest.File(blob: blob, name: name, state: state, bytes: sizes[blob])
      if state == .included {
        if let content = try await source.content(of: blob, in: blobs) {
          try zip.add(content, as: ArchiveManifest.fileName(of: blob))
          file.bytes = content.count
          file.digest = sha256Hex(content)
        } else {
          file = ArchiveManifest.File(blob: blob, name: name, state: .missing)
        }
      }
      files.append(file)
      progress(BackupProgress(.files, index + 1, of: ordered.count))
    }
  }

  mutating func finish(_ format: ArchiveFormat, _ facts: ArchiveFacts) throws(FolioError) -> BackupResult {
    let manifest = ArchiveManifest(
      format: format, created: facts.created, appVersion: facts.appVersion, registryVersion: FolioSchema.version, workspaceName: facts.workspaceName, counts: facts.counts,
      newerChanges: facts.newerChanges, parts: parts, files: files)
    try zip.add(manifest.encoded(), as: ArchiveManifest.fileName)
    let bytes = try zip.finish()
    // Renaming replaces an older file of that name in one step.
    guard rename(partial.path(percentEncoded: false), destination.path(percentEncoded: false)) == 0 else {
      throw .file(NSError(domain: NSPOSIXErrorDomain, code: Int(errno)))
    }
    return BackupResult(url: destination, bytes: bytes, summary: BackupSummary(manifest))
  }

  func discard() { try? FileManager.default.removeItem(at: partial) }
}

/// Gets attachments from this device, and from elsewhere through the source an app gives.
struct AttachmentFinder {
  /// Failures in a row after which nothing more is asked for, so that being offline does not cost one timeout for each attachment.
  private static let patience = 3

  let source: AttachmentSource?
  private var failures = 0

  init(_ source: AttachmentSource?) {
    self.source = source
  }

  static func size(_ url: URL) -> Int? { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }

  /// The bytes, mapped rather than read; nil when they are nowhere to be had.
  mutating func content(of blob: BlobID, in blobs: VaultBlobs?) async throws -> Data? {
    if let url = try await blobs?.localURL(of: blob), let content = try? Data(contentsOf: url, options: .alwaysMapped) { return content }
    guard let url = try await url(of: blob) else { return nil }
    return try? Data(contentsOf: url, options: .alwaysMapped)
  }

  /// Asks the source alone.
  mutating func url(of blob: BlobID) async throws -> URL? {
    guard let source, failures < Self.patience else { return nil }
    do {
      let url = try await source(blob)
      failures = 0
      return url
    } catch {
      try Task.checkCancellation()
      switch error {
      case BlobError.missing, BlobError.corrupt, BlobError.keyUnavailable, BlobError.tooLarge: failures = 0
      default: failures += 1
      }
      return nil
    }
  }
}

/// What an archive's manifest says of the workspace its records come from, read in the same transaction as they are.
struct ArchiveFacts: Sendable {
  let created: Int64
  let appVersion: String
  let workspaceName: String
  let counts: BackupCounts
  let newerChanges: Int

  init(created: Int64, appVersion: String, in transaction: ReadTransaction) throws {
    self.created = created
    self.appVersion = appVersion
    let reads = IndexReads(transaction)
    workspaceName = try reads.settings().name
    counts = try BackupCounts(in: reads)
    // The store keeps what its registry cannot read apart, and `EntityArchive` never sees it.
    let scope = StateScope.vault.rawValue
    newerChanges = try ["foreign_record", "opaque_line"].reduce(0) { total, table in
      total + (try Int.fetchOne(transaction.database, sql: "SELECT count(*) FROM \(table) WHERE scope = ?", arguments: [scope]) ?? 0)
    }
  }
}

/// Everything about one archive being written: which workspace its records are in and which has their files.
struct ArchiveJob: Sendable {
  let format: ArchiveFormat
  let store: VaultStore
  let blobs: VaultBlobs?
  let moment: EditMoment
  let appVersion: String
  var state = ArchiveManifest.File.State.included
  var limits = ZipLimits.standard

  func write(to url: URL, source: AttachmentSource?, _ progress: @escaping BackupProgressHandler) async throws(FolioError) -> BackupResult {
    let empty = try ArchiveBuilder(url, marker: (moment.newID() as PageID).text, limits: limits)
    do {
      return try await BackupWork.run {
        var (builder, facts) = try await store.read { transaction in
          var builder = empty
          try builder.addRecords(in: transaction, progress)
          return (builder, try ArchiveFacts(created: moment.millis, appVersion: appVersion, in: transaction))
        }
        var finder = AttachmentFinder(source)
        try await builder.addFiles(state, from: blobs, &finder, progress)
        try Task.checkCancellation()
        return try builder.finish(format, facts)
      }
    } catch {
      empty.discard()
      throw error
    }
  }
}
