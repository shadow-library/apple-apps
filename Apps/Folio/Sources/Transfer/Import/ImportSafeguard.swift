import FolioCore
import Foundation
import ShadowAppShell
import ShadowStore

/// The workspace as it was before a large import, kept with this device's other backups. A small import is undone as easily by hand.
nonisolated enum ImportSafeguard {
  static let largeRecords = 100

  static func isNeeded(for totals: ImportTotals) -> Bool { totals.records >= largeRecords }

  /// Does nothing for a workspace that is not on disk or holds nothing.
  @concurrent
  static func make(of workspace: FolioWorkspace) async throws {
    guard let blobs = workspace.store.blobDirectory, try await !BackupRestorer(workspace).isEmpty() else { return }
    do {
      try await SafetyBackups(workspace, in: try directory(besideBlobs: blobs), appVersion: AppVersion().text).make(.importing)
    } catch {
      try Task.checkCancellation()
      throw FolioError(.importUnguarded, "The backup before the import failed.", cause: error)
    }
  }

  /// Beside the workspace's own folder, since whatever deletes the workspace deletes that one whole. The device's own backup holds the workspace already.
  static func directory(besideBlobs blobs: URL) throws -> URL {
    let workspace = blobs.deletingLastPathComponent()
    var directory = workspace.deletingLastPathComponent().appending(path: workspace.lastPathComponent + ".backups", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? directory.setResourceValues(values)
    return directory
  }
}

nonisolated extension FolioError.Code {
  static let importUnguarded: Self = "folio.import.no_backup"
}
