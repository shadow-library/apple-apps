import FolioCore
import Foundation
import ShadowAppShell

/// Attachments are files beside the database, so a workspace is never opened in memory: one that must not outlive the process (the app hosting tests, a UI
/// test's memory vault) opens in the app's one temporary folder, emptied first.
nonisolated enum FolioVaultLocation: Sendable, Equatable {
  case vault(FolioVault)
  case temporary
}

nonisolated enum FolioVaultOpener {
  /// `<Application Support>/<bundle id>/Vaults/Default/vault.sqlite`, where the shell expects the vault that syncs.
  static func ownerLocation() throws(VaultOpenError) -> FolioVaultLocation {
    guard !VaultDirectory.isHostedByTests else { return .temporary }
    return .vault(try vault(at: try VaultDirectory.default()))
  }

  static func vault(at directory: URL) throws(VaultOpenError) -> FolioVault {
    guard let vault = FolioVault(directory: directory.deletingLastPathComponent(), name: directory.lastPathComponent) else {
      throw .locationUnavailable("the workspace’s folder has an unusable name")
    }
    return vault
  }

  @concurrent
  static func open(
    _ location: FolioVaultLocation, wallClock: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current }
  ) async throws(VaultOpenError) -> FolioWorkspace {
    let vault =
      switch location {
      case .vault(let vault): vault
      case .temporary: try temporaryVault()
      }
    do {
      return FolioWorkspace(try FolioStore.open(vault, wallClock: wallClock), clock: wallClock, zone: zone)
    } catch {
      throw .openFailed(error.code)
    }
  }

  static func temporaryVault(fileManager: FileManager = .default) throws(VaultOpenError) -> FolioVault {
    let directory = fileManager.temporaryDirectory.appending(path: "com.shadow.apps.folio.temporary-workspace", directoryHint: .isDirectory)
    do {
      if fileManager.fileExists(atPath: directory.path) { try fileManager.removeItem(at: directory) }
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
    return try vault(at: directory.appending(path: VaultDirectory.defaultName, directoryHint: .isDirectory))
  }
}

typealias FolioVaultModel = VaultModel<FolioWorkspace>

extension VaultModel where Opened == FolioWorkspace {
  static func live() -> FolioVaultModel {
    FolioVaultModel { wallClock throws(VaultOpenError) in
      #if DEBUG
        if let mode = FolioUITestMode.current { return try await mode.open(wallClock: wallClock) }
      #endif
      let location = try FolioVaultOpener.ownerLocation()
      WorkspaceDeletion.endInterrupted(at: location)
      return try await FolioVaultOpener.open(location, wallClock: wallClock)
    }
  }
}
