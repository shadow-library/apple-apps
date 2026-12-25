#if DEBUG
  import Foundation
  import ShadowAppShell

  /// Debug builds only: under a UI test a backup made by hand is also put here, as if the owner had saved it, and "Restore a Backup…" hands it over, since a flow can drive
  /// neither the system's save panel nor its file picker. It outlives a relaunch, so what one workspace held can come back in another.
  nonisolated enum FolioUITestBackupFile {
    static var directory: URL {
      FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.folio.id)\(UITestMode.defaultsSuffix).saved-backup", directoryHint: .isDirectory)
    }

    /// Takes the place of the one saved before.
    static func save(_ backup: URL, in folder: URL = directory) throws {
      let files = FileManager.default
      if files.fileExists(atPath: folder.path(percentEncoded: false)) { try files.removeItem(at: folder) }
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      try files.copyItem(at: backup, to: folder.appending(path: backup.lastPathComponent, directoryHint: .notDirectory))
    }

    static func picked(from folder: URL = directory) -> Result<URL, any Error> {
      Result {
        guard let backup = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first else { throw PickedFileError.unavailable }
        return backup
      }
    }
  }
#endif
