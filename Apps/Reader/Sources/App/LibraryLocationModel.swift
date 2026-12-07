import Foundation
import Observation
import ShadowAppShell

/// This device's answer to the welcome: whether the library's state syncs (`synced`: the app launches the shell's sync, and the shell decides where it
/// attaches; iCloud only in a build with CloudKit) or stays here (`thisDevice`: sync is not started until the owner turns it
/// on in Settings). Kept in this device's defaults, never synced.
struct LibraryLocationStore {
  static let key = "com.shadow.apps.reader.library.location"

  let defaults: () -> UserDefaults

  func load() -> LibraryLocation? {
    switch defaults().string(forKey: Self.key) {
    case Self.synced: .synced
    case Self.thisDevice: .thisDevice
    default: nil
    }
  }

  func save(_ location: LibraryLocation) {
    defaults().set(location == .synced ? Self.synced : Self.thisDevice, forKey: Self.key)
  }

  private static let synced = "synced"
  private static let thisDevice = "this-device"
}

@MainActor
@Observable
final class LibraryLocationModel {
  private(set) var choice: LibraryLocation?
  let isICloudAvailable: Bool
  @ObservationIgnored private let store: LibraryLocationStore
  @ObservationIgnored var chosen: ((LibraryLocation) -> Void)?

  init(store: LibraryLocationStore, isICloudAvailable: Bool) {
    self.store = store
    self.isICloudAvailable = isICloudAvailable
    choice = store.load()
  }

  /// The welcome offers iCloud only in a build signed with CloudKit, never under a UI test or while XCTest hosts the app.
  static func live() -> LibraryLocationModel {
    LibraryLocationModel(store: LibraryLocationStore { AppDefaults.suite(for: .reader) }, isICloudAvailable: offersICloud)
  }

  private static var offersICloud: Bool {
    #if DEBUG
      if UITestMode.current != nil { return false }
    #endif
    return !VaultDirectory.isHostedByTests && SyncCapabilities.current.cloudKit != nil
  }

  var syncs: Bool { choice == .synced }

  func choose(_ location: LibraryLocation) {
    store.save(location)
    choice = location
    chosen?(location)
  }
}
