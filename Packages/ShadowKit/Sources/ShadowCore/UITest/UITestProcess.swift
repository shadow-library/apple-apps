import Foundation

/// UI tests run an app as `<bundle id>.uitest` (its `UITest` configuration), with a sandbox container, defaults domain and keychain groups of its own.
public enum UITestBundle {
  public static let suffix = ".uitest"
  static let appPrefix = "com.shadow.apps."

  public static func isUITest(_ bundleIdentifier: String?) -> Bool {
    guard let bundleIdentifier else { return false }
    return bundleIdentifier.hasSuffix(suffix) && bundleIdentifier.count > suffix.count
  }

  /// The `.uitest` variant of an app's bundle id; a variant's own id stays as it is.
  public static func identifier(for app: String) -> String { isUITest(app) ? app : app + suffix }

  /// Exactly `com.shadow.apps.<app>`: a test runner such as `com.shadow.apps.memoir.uitests.xctrunner` is not the app.
  static func isOwnerApp(_ bundleIdentifier: String?) -> Bool {
    guard let bundleIdentifier, bundleIdentifier.hasPrefix(appPrefix) else { return false }
    let app = bundleIdentifier.dropFirst(appPrefix.count)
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

  /// A UI-test launch, or the `.uitest` bundle started any other way than as a test host, makes no keychain call. A test host in the `.uitest` bundle
  /// may: its keychain groups are the variant's own.
  public var isolatesOwnerData: Bool { requestsUITest || (isUITestBundle && !isHostedByTests) }

  /// A UI-test launch or anything in the `.uitest` bundle, a test host included, reaches only `uitest-` zones: the variant keeps the owner's iCloud
  /// container, so its private database holds the owner's zones.
  public var reachesOnlyUITestZones: Bool { requestsUITest || isUITestBundle }

  /// Neither a UI test, the `.uitest` bundle nor a test host asks for a device token, so no push wakes them and the owner's devices are not told of them.
  public var registersForRemoteNotifications: Bool { !requestsUITest && !isUITestBundle && !isHostedByTests }

  /// The owner's app never runs a UI test or hosts tests, and its `.uitest` variant runs only for one of them, so neither stands in for the other.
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
