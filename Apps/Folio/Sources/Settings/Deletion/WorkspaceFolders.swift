import FolioCore
import Foundation

/// The folders a workspace has on this device, and what a deletion makes of them. One rename decides: before it the workspace is whole, after it the app has none and
/// what is left is only being cleared away, by a later launch if need be.
nonisolated struct WorkspaceFolders: Sendable, Equatable {
  private static let asidePrefix = "Deleted-"

  let workspace: URL

  init(_ vault: FolioVault) {
    workspace = vault.databaseURL.deletingLastPathComponent()
    backups = AutomaticBackups.directory(besideBlobs: workspace.appending(path: "blobs", directoryHint: .isDirectory))
  }

  private var parent: URL { workspace.deletingLastPathComponent() }

  /// The backups the app makes by itself are kept beside the workspace.
  private let backups: URL

  /// Throws only when the workspace is still where it was.
  func setAside() throws {
    let files = FileManager.default
    guard files.fileExists(atPath: workspace.path(percentEncoded: false)) else { return }
    try setAside(workspace)
    setBackupsAside()
  }

  /// Also for a deletion that was stopped before it came to them, and for a backup that was still being made and made their folder again. False when they are still there.
  @discardableResult
  func setBackupsAside() -> Bool {
    guard FileManager.default.fileExists(atPath: backups.path(percentEncoded: false)) else { return true }
    return (try? setAside(backups)) != nil
  }

  private func setAside(_ folder: URL) throws {
    let files = FileManager.default
    let aside = parent.appending(path: Self.asidePrefix + UUID().uuidString, directoryHint: .isDirectory)
    try files.createDirectory(at: aside, withIntermediateDirectories: true)
    do {
      try files.moveItem(at: folder, to: aside.appending(path: folder.lastPathComponent, directoryHint: .isDirectory))
    } catch {
      try? files.removeItem(at: aside)
      throw error
    }
  }

  /// Whether a deletion was stopped after it had decided and before the app began again: nothing is here but what was set aside.
  var wasInterrupted: Bool { !FileManager.default.fileExists(atPath: workspace.path(percentEncoded: false)) && !setAsideFolders().isEmpty }

  /// Whether everything that was set aside is gone.
  @discardableResult
  func clearAway() -> Bool {
    setAsideFolders().reduce(true) { cleared, folder in (try? FileManager.default.removeItem(at: folder)) != nil && cleared }
  }

  private func setAsideFolders() -> [URL] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: parent.path(percentEncoded: false))) ?? []
    return names.filter { $0.hasPrefix(Self.asidePrefix) }.map { parent.appending(path: $0, directoryHint: .isDirectory) }
  }
}
