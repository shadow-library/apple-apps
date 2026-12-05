import Foundation

/// An app is `com.shadow.apps.<app>` (the owner's), `dev.shadow.apps.<app>` (a Debug build) or `test.shadow.apps.<app>` (its `UITest` configuration), each
/// with a sandbox container, defaults domain and keychain groups of its own.
public enum UITestBundle {
  public static let prefix = "test.shadow.apps."
  static let ownerPrefixes = ["com.shadow.apps.", "dev.shadow.apps."]

  public static func isUITest(_ bundleIdentifier: String?) -> Bool { isApp(bundleIdentifier, under: prefix) }

  /// The `test.…` variant of an app's bundle id. Any other id is prefixed whole, so the result is never an app the owner or a developer uses.
  public static func identifier(for app: String) -> String {
    if isUITest(app) { return app }
    guard let owner = ownerPrefixes.first(where: { isApp(app, under: $0) }) else { return prefix + app }
    return prefix + app.dropFirst(owner.count)
  }

  /// An app whose data a person made: a Release or a Debug build.
  static func isOwnerApp(_ bundleIdentifier: String?) -> Bool { ownerPrefixes.contains { isApp(bundleIdentifier, under: $0) } }

  /// Exactly `<prefix><app>`: a test runner such as `com.shadow.apps.memoir.uitests.xctrunner` is not the app.
  private static func isApp(_ bundleIdentifier: String?, under prefix: String) -> Bool {
    guard let bundleIdentifier, bundleIdentifier.hasPrefix(prefix) else { return false }
    let app = bundleIdentifier.dropFirst(prefix.count)
    return !app.isEmpty && !app.contains(".")
  }
}

/// What decides whether a process may reach the owner's data: its arguments, its bundle id and whether XCTest hosts it.
public struct UITestProcess: Sendable, Equatable {
  public let arguments: [String]
  public let bundleIdentifier: String?
  public let isHostedByTests: Bool

  public init(arguments: [String], bundleIdentifier: String? = nil, isHostedByTests: Bool = false) {
    self.arguments = arguments
    self.bundleIdentifier = bundleIdentifier
    self.isHostedByTests = isHostedByTests
  }

  public static var current: UITestProcess {
    let process = ProcessInfo.processInfo
    return UITestProcess(
      arguments: process.arguments, bundleIdentifier: Bundle.main.bundleIdentifier, isHostedByTests: process.environment["XCTestConfigurationFilePath"] != nil)
  }

  /// Any `-ShadowUITest*` argument, whether or not the options parse.
  public var requestsUITest: Bool { arguments.contains { $0.hasPrefix(UITestLaunchOptions.flag) } }

  public var isUITestBundle: Bool { UITestBundle.isUITest(bundleIdentifier) }

  /// A UI-test launch, or the `test.…` bundle started any other way than as a test host, makes no keychain call. A test host in the `test.…` bundle
  /// may: its keychain groups are the variant's own.
  public var isolatesOwnerData: Bool { requestsUITest || (isUITestBundle && !isHostedByTests) }

  /// A UI-test launch or anything in the `test.…` bundle, a test host included, reaches only `uitest-` zones: the variant names the development
  /// iCloud container, whose private database holds a developer's zones.
  public var reachesOnlyUITestZones: Bool { requestsUITest || isUITestBundle }

  /// Neither a UI test, the `test.…` bundle nor a test host asks for a device token, so no push wakes them and the owner's devices are not told of them.
  public var registersForRemoteNotifications: Bool { !requestsUITest && !isUITestBundle && !isHostedByTests }

  /// The owner's app never runs a UI test or hosts tests, and its `test.…` variant runs only for one of them, so neither stands in for the other.
  public func validate() throws(UITestLaunchError) {
    if requestsUITest {
      guard isUITestBundle else { throw .notUITestBundle(bundleIdentifier) }
      return
    }
    guard let bundleIdentifier else { return }
    if isHostedByTests, UITestBundle.isOwnerApp(bundleIdentifier) { throw .ownerAppHostingTests(bundleIdentifier) }
    if !isHostedByTests, isUITestBundle { throw .uiTestBundleOutsideUITest(bundleIdentifier) }
  }
}
