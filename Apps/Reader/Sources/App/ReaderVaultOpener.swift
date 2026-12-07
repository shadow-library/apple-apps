import Foundation
import ReaderCore
import ShadowAppShell
import ShadowCore
import ShadowStore

/// The content store keeps chapter text as blobs, which only a store on disk holds, so a library never opens in memory: one that must not outlive the
/// process (the app hosting tests, a UI test's memory vault) opens in the app's one temporary folder, emptied first.
nonisolated enum ReaderVaultLocation: Sendable, Equatable {
  case vault(ReaderVault)
  case temporary
}

/// The library's two stores and the folder its device-local work (resumable catalog downloads) lives in.
nonisolated struct ReaderOpenedLibrary: Sendable {
  let stores: ReaderStores
  let workDirectory: URL
}

nonisolated enum ReaderVaultOpenError: ShadowError, Equatable {
  case locationUnavailable(String)
  case openFailed(String)

  var code: String {
    switch self {
    case .locationUnavailable: "reader_vault.location_unavailable"
    case .openFailed: "reader_vault.open_failed"
    }
  }

  var errorDescription: String? {
    switch self {
    case .locationUnavailable(let reason), .openFailed(let reason): reason
    }
  }

  var vaultOpenError: VaultOpenError {
    switch self {
    case .locationUnavailable(let reason): .locationUnavailable(reason)
    case .openFailed(let reason): .openFailed(reason)
    }
  }
}

nonisolated enum ReaderVaultOpener {
  static let workFolderName = "Work"

  /// `<Application Support>/<bundle id>/Vaults/`: the main store at `Default/vault.sqlite`, the content store at `Default-content/content.sqlite`.
  static func ownerVault(fileManager: FileManager = .default, bundleIdentifier: String? = Bundle.main.bundleIdentifier) throws(ReaderVaultOpenError) -> ReaderVault {
    guard let bundleIdentifier else { throw .locationUnavailable("the app has no bundle identifier") }
    let support: URL
    do {
      support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
    return try vault(in: support.appending(path: bundleIdentifier).appending(path: "Vaults", directoryHint: .isDirectory))
  }

  static func vault(in directory: URL) throws(ReaderVaultOpenError) -> ReaderVault {
    do {
      return try ReaderVault(directory: directory)
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
  }

  static func ownerLocation() throws(ReaderVaultOpenError) -> ReaderVaultLocation {
    guard !VaultDirectory.isHostedByTests else { return .temporary }
    return .vault(try ownerVault())
  }

  @concurrent
  static func open(_ location: ReaderVaultLocation, wallClock: @escaping @Sendable () -> Date = { Date() }) async throws(ReaderVaultOpenError) -> ReaderOpenedLibrary {
    let vault =
      switch location {
      case .vault(let vault): vault
      case .temporary: try temporaryVault()
      }
    let work = workDirectory(for: vault)
    do {
      try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
    do {
      return ReaderOpenedLibrary(stores: try ReaderStores.open(in: vault, wallClock: wallClock), workDirectory: work)
    } catch {
      throw .openFailed(error.localizedDescription)
    }
  }

  static func temporaryVault(fileManager: FileManager = .default) throws(ReaderVaultOpenError) -> ReaderVault {
    let directory = fileManager.temporaryDirectory.appending(path: "com.shadow.apps.reader.temporary-library", directoryHint: .isDirectory)
    do {
      if fileManager.fileExists(atPath: directory.path) { try fileManager.removeItem(at: directory) }
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
    return try vault(in: directory)
  }

  /// Beside the library's stores, under its name, so a second library never resumes the first one's downloads.
  static func workDirectory(for vault: ReaderVault) -> URL {
    vault.directory.appending(path: "\(vault.name)-\(workFolderName)", directoryHint: .isDirectory)
  }
}

typealias ReaderVaultModel = VaultModel<ReaderOpenedLibrary>

extension VaultModel where Opened == ReaderOpenedLibrary {
  static func live() -> ReaderVaultModel {
    ReaderVaultModel { wallClock throws(VaultOpenError) in
      do throws(ReaderVaultOpenError) {
        #if DEBUG
          if let mode = ReaderUITestMode.current { return try await mode.open(wallClock: wallClock) }
        #endif
        return try await ReaderVaultOpener.open(try ReaderVaultOpener.ownerLocation(), wallClock: wallClock)
      } catch {
        throw error.vaultOpenError
      }
    }
  }
}
