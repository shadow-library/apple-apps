import Foundation
import ShadowCore
import ShadowSyncRuntime

/// Where an app keeps its vault: `<Application Support>/<bundle id>/Vaults/Default/`, with sync's own files beside it (`SyncPaths`).
public nonisolated enum VaultDirectory {
  public static let defaultName = "Default"

  public static func `default`(fileManager: FileManager = .default, bundleIdentifier: String? = Bundle.main.bundleIdentifier) throws(VaultOpenError) -> URL {
    guard let bundleIdentifier else { throw .locationUnavailable("the app has no bundle identifier") }
    do {
      let support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      return support.appending(path: bundleIdentifier).appending(path: "Vaults").appending(path: defaultName)
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
  }

  /// Debug builds only: runs the app as XCTest hosts it (its vault in memory, sync inert, the demo in a temporary directory), as a UI test launches it; see
  /// `UITestMode` for the rest of what it isolates.
  public static let uiTestLaunchArgument = UITestLaunchOptions.flag

  public static var isHostedByTests: Bool {
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return true }
    #if DEBUG
      return UITestMode.current != nil
    #else
      return false
    #endif
  }

  /// A Mac has no protection before the first unlock, so an open failure there is always a failure.
  public static func hasUnlockedSinceBoot() async -> Bool {
    #if os(macOS)
      return true
    #else
      guard let paths = try? SyncPaths.live() else { return true }
      return FirstUnlockProbe(url: paths.firstUnlock).hasUnlockedSinceBoot()
    #endif
  }
}
