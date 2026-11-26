import Foundation
import SwiftUI

/// The defaults the shell and an app keep device choices in: `.standard`, except under a UI test (Debug builds, `UITestMode`), where the owner's domain is
/// replaced by the app's `.uitest` suite. Every defaults use of the shell goes through here.
public nonisolated enum AppDefaults {
  public static func suite(for identity: AppIdentity) -> UserDefaults {
    resolve(nil, for: identity)
  }

  /// `defaults` as given, or `.standard` when nil. Under a UI test whatever is given becomes the `.uitest` suite: a `UserDefaults` does not say which
  /// domain it opens, so none is trusted to be other than the owner's.
  public static func resolve(_ defaults: UserDefaults?, for identity: AppIdentity) -> UserDefaults {
    #if DEBUG
      resolve(defaults, for: identity, in: UITestMode.current)
    #else
      defaults ?? .standard
    #endif
  }

  /// A suite by name; nil, or the bundle id (under which `UserDefaults(suiteName:)` opens the app's own domain), is `suite(for:)`.
  public static func suite(named name: String?, for identity: AppIdentity) -> UserDefaults {
    suite(named: name, bundleIdentifier: Bundle.main.bundleIdentifier) { suite(for: identity) }
  }

  static func suite(named name: String?, bundleIdentifier: String?, otherwise own: () -> UserDefaults) -> UserDefaults {
    guard let name, name != bundleIdentifier else { return own() }
    guard let suite = UserDefaults(suiteName: name) else { fatalError("The defaults suite \(name) cannot be opened.") }
    return suite
  }

  #if DEBUG
    static func resolve(_ defaults: UserDefaults?, for identity: AppIdentity, in mode: UITestMode?) -> UserDefaults {
      mode?.defaults(for: identity) ?? defaults ?? .standard
    }
  #endif
}

extension View {
  /// Points `@AppStorage` below at `AppDefaults.suite(for:)`, so it follows a UI test's suite as the shell does.
  public func appDefaults(_ identity: AppIdentity) -> some View {
    defaultAppStorage(AppDefaults.suite(for: identity))
  }
}
