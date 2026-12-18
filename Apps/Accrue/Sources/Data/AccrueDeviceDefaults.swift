import Foundation
import ShadowAppShell

/// This device's own Shadow Accrue preferences, every defaults key under `com.shadow.apps.accrue.`: "Remind me on this device", whether exchange rates are
/// fetched, whether the welcome was seen. The shell's keys stay: the AI settings belong to the provider connection, as its key in the
/// keychain does, and sync's recovery records describe the vault at its sync location, which deleting on this device does not remove.
nonisolated struct AccrueDeviceDefaults {
  static let prefix = "\(AppIdentity.accrue.id)."
  static let kept = ["\(AppIdentity.accrue.id).ai.", "\(AppIdentity.accrue.id).sync."]

  /// The owner's defaults (`AppDefaults`), which under a UI test are the app's `.uitest` suite.
  static var suite: UserDefaults {
    #if DEBUG
      suite(in: AccrueUITestMode.current)
    #else
      AppDefaults.suite(for: .accrue)
    #endif
  }

  let defaults: UserDefaults

  /// Returns the keys it removed, sorted.
  @discardableResult
  func forget() -> [String] {
    let keys = defaults.dictionaryRepresentation().keys.filter { key in key.hasPrefix(Self.prefix) && !Self.kept.contains { key.hasPrefix($0) } }.sorted()
    for key in keys { defaults.removeObject(forKey: key) }
    return keys
  }
}
