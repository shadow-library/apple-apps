import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

public struct RestoredBackup: Sendable, Equatable {
  public let summary: BackupSummary
  /// Attachments the pages name whose files could not be put back.
  public let missing: [MissingAttachment]
}

/// Puts a backup back, either as the whole of an empty workspace or as a copy beside what a workspace holds.
public struct BackupRestorer: Sendable {
  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  private static let kinds = Set(FolioKind.allCases.map(\.entityKind))

  /// Whether the workspace can take a backup exactly: it never held anything, not even something deleted since.
  public func isEmpty() async throws(FolioError) -> Bool {
    do throws(StoreError) {
      return try await workspace.store.read { transaction in try !transaction.holdsEntities(ofKinds: Self.kinds) }
    } catch {
      throw .wrapping(error)
    }
  }

  /// Makes an empty workspace what the backup holds: the same pages under the same ids, with their versions, the trash and the settings. All of it appears at once or
  /// not at all. Attachments the file does not hold are asked for from `source`.
  @concurrent
  public func restoreExactly(
    from url: URL, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> RestoredBackup {
    let work = ArchiveScratch.newDirectory(for: workspace)
    defer { try? FileManager.default.removeItem(at: work) }
    return try await BackupWork.run {
      let reader = try ArchiveReader(url, as: .backup)
      let files = reader.manifest.files.map(\.blob.description)
      try await UnfinishedCopies.begin(files)
      defer { UnfinishedCopies.end(files) }
      guard try await isEmpty() else { throw FolioError.workspaceHoldsPages }
      let now = workspace.moment()
      var entities = [ImportedEntity]()
      for (index, part) in reader.manifest.parts.enumerated() {
        try Task.checkCancellation()
        entities += try reader.records(part).map { $0.restored(at: now) }
        progress(BackupProgress(.records, index + 1, of: reader.manifest.parts.count))
      }
      var staging = Staging(blobs: workspace.blobs, work: work)
      do {
        try await workspace.write { _, transaction in try UnfinishedCopies.note(files, in: transaction.database) }
        try await staging.stage(reader, AttachmentFinder(source), progress)
        try Task.checkCancellation()
        let staged = staging.staged
        let stamp = WriteStamp(madeWith: reader.manifest, before: now.now)
        let part = StoreImport(
          store: workspace.store, entities: entities, kinds: Self.kinds, stamp: stamp,
          alongside: { database in
            for blob in staged { try blob.record(in: database) }
            try UnfinishedCopies.forget(files, in: database)
          })
        do {
          _ = try await VaultStore.importEntities([part])
        } catch StoreError.importRefused(let reason) {
          throw try await isEmpty() ? FolioError.damaged(reason) : .workspaceHoldsPages
        }
      } catch {
        staging.discard()
        await UnfinishedCopies(workspace).takeBack([], files: files)
        throw error
      }
      return RestoredBackup(summary: BackupSummary(reader.manifest), missing: staging.missing)
    }
  }

  /// Puts the pages of a backup into one new folder, at the end of the workspace or inside a page, all under new ids and linked to one another as they were. Templates come after those
  /// the workspace has, recurring ones paused, and a tag is matched to one of the same name. Versions, kept texts, the trash, favorites and settings stay behind.
  @concurrent
  public func restoreAsCopy(
    from url: URL, folder title: String, inside page: PageID? = nil, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> CopiedContent {
    try await ArchiveScratch.using(url, as: .backup, for: workspace, progress: progress) { reader, scratch in
      var copier = ContentCopier(reader, through: scratch, into: workspace, source: source)
      return try await copier.copy(into: page.map { .page($0) } ?? .workspace, folder: title, progress)
    }
  }
}

extension WriteStamp {
  /// What a backup brings back counts as written when the backup was made, so that what other devices did since wins once the workspace syncs with them.
  fileprivate init(madeWith manifest: ArchiveManifest, before now: Date) {
    let content = ([String(manifest.created)] + manifest.parts.map(\.digest)).joined(separator: "|")
    self.init(
      date: min(Date(timeIntervalSince1970: Double(manifest.created) / 1000), now), replica: ReplicaID(derivedID("\(FolioCore.identifier).backup-stamp", content)))
  }
}

extension ImportedEntity {
  /// What was in the trash, or a template that was deleted, is kept as long again from now: its days may be over since the backup was made.
  fileprivate func restored(at now: EditMoment) -> ImportedEntity {
    guard case .record(let ref, var fields) = self else { return self }
    switch FolioKind(ref.kind) {
    case .page: if let trashed = fields[PageField.trashed.rawValue], !trashed.isNull { fields[PageField.trashed.rawValue] = now.millis.stored }
    case .template:
      if let removed = fields[CommonField.removed.rawValue], CommonField.isRemoved(removed) {
        fields[CommonField.removed.rawValue] = CommonField.removed(removed, restoredAt: now.millis)
      }
    default: return self
    }
    return .record(ref, fields: fields)
  }
}

/// Attachment files put in place under their own ids, one at a time, which nothing knows until the import that names them commits.
private struct Staging {
  let blobs: VaultBlobs?
  let work: URL
  private(set) var staged = [StagedBlob]()
  private(set) var missing = [MissingAttachment]()

  init(blobs: VaultBlobs?, work: URL) {
    self.blobs = blobs
    self.work = work
  }

  mutating func stage(_ reader: ArchiveReader, _ finder: AttachmentFinder, _ progress: BackupProgressHandler) async throws {
    var finder = finder
    let files = reader.manifest.files
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    for (index, file) in files.enumerated() {
      try Task.checkCancellation()
      if try await !stage(file, reader, &finder) { missing.append(MissingAttachment(id: file.blob, name: file.name)) }
      progress(BackupProgress(.files, index + 1, of: files.count))
    }
  }

  /// False when the file is nowhere to be had.
  private mutating func stage(_ file: ArchiveManifest.File, _ reader: ArchiveReader, _ finder: inout AttachmentFinder) async throws -> Bool {
    guard let blobs else { return false }
    if try await blobs.localURL(of: file.blob) != nil { return true }
    let extracted = work.appending(path: "attachment", directoryHint: .notDirectory)
    let source: URL
    if file.state == .included {
      try reader.content(of: file).write(to: extracted)
      source = extracted
    } else if let url = try await finder.url(of: file.blob) {
      source = url
    } else {
      return false
    }
    do {
      staged.append(try await blobs.stage(contentsOf: source, as: file.blob, spare: work.appending(path: "spare", directoryHint: .notDirectory)))
      return true
    } catch BlobError.alreadyHeld {
      // The store knows the attachment and has let its file go, so it comes from the cloud like any other.
      return false
    }
  }

  func discard() {
    for blob in staged { blobs?.discard(blob) }
  }
}
