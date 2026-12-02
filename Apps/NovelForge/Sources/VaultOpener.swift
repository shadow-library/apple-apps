import Foundation
import NovelForgeCore
import ShadowAppShell
import ShadowStore

nonisolated enum VaultOpener {
  static func defaultLocation(fileManager: FileManager = .default, bundleIdentifier: String? = Bundle.main.bundleIdentifier) throws(VaultOpenError) -> StoreLocation {
    .file(try VaultDirectory.default(fileManager: fileManager, bundleIdentifier: bundleIdentifier).appending(path: "vault.sqlite"))
  }

  /// The app's own vault; under a UI test the run's (`NovelForgeUITestMode`), and an in-memory one while XCTest hosts the app.
  static func appLocation() throws(VaultOpenError) -> StoreLocation {
    #if DEBUG
      if let mode = NovelForgeUITestMode.current { return try mode.location() }
    #endif
    guard !VaultDirectory.isHostedByTests else { return .inMemory }
    return try defaultLocation()
  }

  /// Opens the app's vault; under a UI test it is seeded with the launch's scenario first.
  static func openApp(wallClock: @escaping @Sendable () -> Date) async throws(VaultOpenError) -> VaultStore {
    let location = try appLocation()
    let store = try await open(location, wallClock: wallClock)
    #if DEBUG
      try await NovelForgeUITestMode.current?.seed(store, at: location)
    #endif
    return store
  }

  /// `wallClock` stamps the store's changes; sync needs `SyncEngine.wallClock(preferring:)` of the trusted clock it is given.
  @concurrent
  static func open(_ location: StoreLocation, wallClock: @escaping @Sendable () -> Date = { Date() }) async throws(VaultOpenError) -> VaultStore {
    do {
      switch location {
      case .file(let url): return try NovelForgeStore.open(at: url, wallClock: wallClock)
      case .inMemory: return try NovelForgeStore.openInMemory(wallClock: wallClock)
      }
    } catch {
      throw .openFailed(error.localizedDescription)
    }
  }
}
