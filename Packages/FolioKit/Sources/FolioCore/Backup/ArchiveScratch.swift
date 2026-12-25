import Foundation
import ShadowCore
import ShadowStore

/// The records of an archive in a workspace of their own, for as long as they are read or written. It gives a copy everything the index does, such as repaired trees,
/// and keeps the archive on the disk rather than in memory.
struct ArchiveScratch {
  let workspace: FolioWorkspace
  private let directory: URL

  /// Versions, kept texts and settings are no part of a copy.
  private static let kinds = Set(FolioKind.allCases).subtracting([.version, .conflict, .settings])

  init(for workspace: FolioWorkspace) throws(FolioError) {
    let moment = workspace.moment()
    directory = Self.newDirectory(for: workspace)
    guard let vault = FolioVault(directory: directory) else { throw FolioError(.backupFile, "The working folder cannot be used.") }
    self.workspace = FolioWorkspace(try FolioStore.open(vault, wallClock: { moment.now }), clock: { moment.now }, zone: { moment.zone })
  }

  static func newDirectory(for workspace: FolioWorkspace) -> URL {
    let moment = workspace.moment()
    let id: PageID = moment.newID()
    return FileManager.default.temporaryDirectory.appending(path: "folio-archive-\(moment.device)-\(id)", directoryHint: .isDirectory)
  }

  /// Opens an archive, reads its records into a scratch workspace and gives both to the body.
  static func using<Value>(
    _ url: URL, as format: ArchiveFormat, for workspace: FolioWorkspace, progress: BackupProgressHandler = { _ in },
    _ body: (ArchiveReader, FolioWorkspace) async throws -> Value
  ) async throws(FolioError) -> Value {
    try await BackupWork.run {
      let reader = try ArchiveReader(url, as: format)
      let scratch = try ArchiveScratch(for: workspace)
      defer { scratch.close() }
      try await scratch.load(reader, progress)
      return try await body(reader, scratch.workspace)
    }
  }

  func close() {
    try? workspace.store.close()
    try? FileManager.default.removeItem(at: directory)
  }

  private func load(_ reader: ArchiveReader, _ progress: BackupProgressHandler) async throws {
    let parts = reader.manifest.parts.filter { Self.kinds.contains($0.kind) }
    for (index, part) in parts.enumerated() {
      try Task.checkCancellation()
      let entities = try reader.records(part).filter { part.kind == .template || !Self.isRemoved($0) }
      do {
        _ = try await VaultStore.importEntities([StoreImport(store: workspace.store, entities: entities, kinds: [part.kind.entityKind], guardedBy: .eachEntityAbsent)])
      } catch StoreError.importRefused(let reason) {
        throw FolioError.damaged(reason)
      }
      progress(BackupProgress(.checking, index + 1, of: parts.count))
    }
    // A deleted reusable block is still shown where it was put, and is no part of a copy: each place gets its words.
    for deleted in try await workspace.read({ reads in try DeletedTemplates.load(in: reads).templates }) { try await TemplateWrites(workspace).deleteForever(deleted.id) }
  }

  private static func isRemoved(_ entity: ImportedEntity) -> Bool {
    guard case .record(_, let fields) = entity else { return false }
    return CommonField.isRemoved(fields[CommonField.removed.rawValue])
  }
}
