import Foundation

/// The defaults a demo's screens keep their device choices in, a suite of the app's own (`<app id>.demo`), so the demo never reads or writes a key of the
/// owner's; `DemoSession` empties it on entering and leaving. Under a UI test it is `<app id>.uitest.demo`.
public nonisolated enum DemoDefaults {
  public static func suiteName(for identity: AppIdentity) -> String {
    #if DEBUG
      suiteName(for: identity, in: UITestMode.current)
    #else
      ownSuiteName(for: identity)
    #endif
  }

  #if DEBUG
    static func suiteName(for identity: AppIdentity, in mode: UITestMode?) -> String {
      mode?.demoDefaultsSuiteName(for: identity) ?? ownSuiteName(for: identity)
    }
  #endif

  public static func suite(for identity: AppIdentity) -> UserDefaults {
    let name = suiteName(for: identity)
    guard let suite = UserDefaults(suiteName: name) else { fatalError("The demo defaults suite \(name) cannot be opened.") }
    return suite
  }

  /// Never the app's own domain, which `UserDefaults(suiteName:)` would open under the bundle id.
  public static func clear(suiteName: String, bundleIdentifier: String? = Bundle.main.bundleIdentifier) {
    precondition(suiteName != bundleIdentifier, "The demo never empties the app's own defaults domain.")
    UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
  }

  private static func ownSuiteName(for identity: AppIdentity) -> String { "\(identity.id).demo" }
}
