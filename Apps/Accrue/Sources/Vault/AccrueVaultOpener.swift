import AccrueCore
import Foundation
import ShadowAppShell
import ShadowStore

nonisolated enum AccrueVaultLocation: Sendable, Equatable {
  case vault(AccrueVault)
  case inMemory
}

nonisolated struct AccrueOpenedVault: Sendable {
  let store: VaultStore
  let clock: AccrueClock
  var isDemo = false
}

nonisolated enum AccrueVaultOpener {
  static func defaultVault(fileManager: FileManager = .default, bundleIdentifier: String? = Bundle.main.bundleIdentifier) throws(AccrueVaultOpenError) -> AccrueVault {
    guard let bundleIdentifier else { throw .locationUnavailable("the app has no bundle identifier") }
    let support: URL
    do {
      support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
    do {
      return try AccrueVault(directory: support.appending(path: bundleIdentifier).appending(path: "Vaults", directoryHint: .isDirectory))
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
  }

  static var isHostedByTests: Bool { VaultDirectory.isHostedByTests }

  /// The app's own vault, or an in-memory store while XCTest hosts the app; under a UI test, `appLocation(in:)`.
  static func appLocation() throws(AccrueVaultOpenError) -> AccrueVaultLocation {
    #if DEBUG
      try appLocation(in: AccrueUITestMode.current)
    #else
      try ownerLocation()
    #endif
  }

  static func ownerLocation() throws(AccrueVaultOpenError) -> AccrueVaultLocation {
    guard !isHostedByTests else { return .inMemory }
    return .vault(try defaultVault())
  }

  @concurrent
  static func open(_ location: AccrueVaultLocation, clock: AccrueClock = .device) async throws(AccrueVaultOpenError) -> AccrueOpenedVault {
    do {
      let store =
        switch location {
        case .vault(let vault): try AccrueStore.open(vault, wallClock: clock.now)
        case .inMemory: try AccrueStore.openInMemory(wallClock: clock.now)
        }
      return AccrueOpenedVault(store: store, clock: clock)
    } catch {
      throw .openFailed(error.localizedDescription)
    }
  }
}
