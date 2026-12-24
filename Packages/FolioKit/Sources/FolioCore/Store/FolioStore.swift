import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// Where a workspace's vault lives. The store owns its whole directory, so nothing else is kept in it.
public struct FolioVault: Sendable, Equatable {
  public static let defaultName = "Default"

  private static let databaseName = "vault.sqlite"

  public let directory: URL
  public let name: String

  /// Nil for a name that is not 1 to 64 ASCII letters, digits, spaces, hyphens or underscores, or that starts with a space.
  public init?(directory: URL, name: String = defaultName) {
    let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 -_")
    guard (1...64).contains(name.utf8.count), name.first != " ", name.allSatisfy(allowed.contains) else { return nil }
    self.directory = directory
    self.name = name
  }

  public var databaseURL: URL { directory.appending(path: name, directoryHint: .isDirectory).appending(path: Self.databaseName, directoryHint: .notDirectory) }
}

public enum FolioStore {
  public static func open(_ vault: FolioVault, wallClock: @escaping @Sendable () -> Date = { Date() }) throws(FolioError) -> VaultStore {
    try open(at: .file(vault.databaseURL), wallClock: wallClock)
  }

  /// Keeps no attachments, since blobs are files beside a database on disk.
  public static func openInMemory(wallClock: @escaping @Sendable () -> Date = { Date() }) throws(FolioError) -> VaultStore {
    try open(at: .inMemory, wallClock: wallClock)
  }

  private static func open(at location: StoreLocation, wallClock: @escaping @Sendable () -> Date) throws(FolioError) -> VaultStore {
    let reconciler = FolioReconciler()
    do throws(StoreError) {
      return try VaultStore.open(
        location, registry: FolioSchema.registry, migrations: reconciler.migrations + SyncEngine.migrations, wallClock: wallClock, reconciler: reconciler, backup: .adjustable,
        admittedClasses: [.general])
    } catch {
      if case .registryDowngrade = error { throw FolioError(.newerVault, "A newer version of the app wrote this workspace.", cause: error) }
      throw .wrapping(error)
    }
  }
}
