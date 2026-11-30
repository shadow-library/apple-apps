import Foundation
import ShadowCore
import XCTest

/// A flow's launch choices. The run id and the CloudKit zone (`uitest-<run id>`) come from the runner when the flow runs, and a disk vault's key from the
/// flow, so no flow names them.
public struct UITestLaunch: Sendable, Equatable {
  public static let localeArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
  public static let platformArguments: [String] = {
    #if os(macOS)
      ["-ApplePersistenceIgnoreState", "YES"]
    #else
      []
    #endif
  }()
  public static let localeEnvironment = ["LANG": "en_US.UTF-8"]

  public enum Sync: String, Sendable, CaseIterable {
    case inert
    case cloudKit
    case cloudKitPaused
  }

  public var scenario: String?
  public var clock: UITestLaunchOptions.Clock
  public var timeZone: TimeZone?
  public var vault: UITestLaunchOptions.Vault
  public var sync: Sync
  public var appearance: UITestLaunchOptions.Appearance?
  public var animations: UITestLaunchOptions.Animations
  /// The app whose `.uitest` variant runs (`UITestBundle.identifier(for:)`); nil is the UI-test target's own application, which its scheme builds in the
  /// `UITest` configuration, launched from the path Xcode built rather than whichever copy of the bundle id Launch Services finds.
  public var bundleIdentifier: String?

  public init(
    scenario: String? = nil, clock: UITestLaunchOptions.Clock = .system, timeZone: TimeZone? = nil, vault: UITestLaunchOptions.Vault = .memory, sync: Sync = .inert,
    appearance: UITestLaunchOptions.Appearance? = nil, animations: UITestLaunchOptions.Animations = .off, bundleIdentifier: String? = nil
  ) {
    self.scenario = scenario
    self.clock = clock
    self.timeZone = timeZone
    self.vault = vault
    self.sync = sync
    self.appearance = appearance
    self.animations = animations
    self.bundleIdentifier = bundleIdentifier
  }

  /// Outside the runner there is no run id, and a disk vault or CloudKit cannot run without one.
  public var needsRunID: Bool { vault == .disk || sync != .inert }

  public static func zone(forRunID runID: String) -> String { UITestLaunchOptions.zonePrefix + runID }

  /// `vaultKey` names a disk vault (the flow's id, so each flow of a run has its own); a memory vault takes none.
  public func options(runID: String?, vaultKey: String? = nil) throws(UITestLaunchError) -> UITestLaunchOptions {
    let sync: UITestLaunchOptions.Sync
    switch (self.sync, runID) {
    case (.inert, _): sync = .inert
    case (.cloudKit, let runID?): sync = .cloudKit(zone: Self.zone(forRunID: runID))
    case (.cloudKitPaused, let runID?): sync = .cloudKitPaused(zone: Self.zone(forRunID: runID))
    case (.cloudKit, nil), (.cloudKitPaused, nil): throw .cloudKitWithoutRunID
    }
    return try UITestLaunchOptions(
      scenario: scenario, clock: clock, timeZone: timeZone, vault: vault, runID: runID, vaultKey: vault == .disk ? vaultKey : nil, sync: sync,
      appearance: appearance, animations: animations)
  }

  public func arguments(runID: String?, vaultKey: String? = nil) throws(UITestLaunchError) -> [String] {
    try options(runID: runID, vaultKey: vaultKey).arguments + Self.localeArguments + Self.platformArguments
  }

  /// `TZ` makes the app's `TimeZone.current` the launch's zone, which `-ShadowUITestTimeZone` alone leaves at the device's; without a zone it is removed.
  public func environment(merging base: [String: String]) -> [String: String] {
    var environment = base.merging(Self.localeEnvironment) { $1 }
    environment["TZ"] = timeZone?.identifier
    return environment
  }

  public var targetBundleIdentifier: String? { bundleIdentifier.map(UITestBundle.identifier(for:)) }

  @MainActor
  public func application(runID: String?, vaultKey: String? = nil) throws(UITestLaunchError) -> XCUIApplication {
    let app = targetBundleIdentifier.map { XCUIApplication(bundleIdentifier: $0) } ?? XCUIApplication()
    try configure(app, runID: runID, vaultKey: vaultKey)
    return app
  }

  /// Terminates `app` and launches it again with this launch's arguments and environment, as switching to `cloudKitPaused` needs.
  @MainActor
  public func relaunch(_ app: XCUIApplication, runID: String?, vaultKey: String? = nil) throws(UITestLaunchError) {
    try configure(app, runID: runID, vaultKey: vaultKey)
    app.terminate()
    app.launch()
    if !LaunchHealth.windowAppears(in: app, within: LaunchHealth.windowTimeout) { XCTFail(LaunchWindowWatch.missingWindowMessage) }
  }

  @MainActor
  private func configure(_ app: XCUIApplication, runID: String?, vaultKey: String?) throws(UITestLaunchError) {
    app.launchArguments = try arguments(runID: runID, vaultKey: vaultKey)
    app.launchEnvironment = environment(merging: app.launchEnvironment)
  }

  /// The home button on the phone; on the Mac the app is hidden (Command-H), which takes its windows off screen.
  @MainActor
  public static func sendToBackground(_ app: XCUIApplication) {
    #if os(macOS)
      app.typeKey("h", modifierFlags: .command)
    #elseif os(iOS)
      XCUIDevice.shared.press(.home)
    #endif
  }

  @MainActor
  public static func bringToForeground(_ app: XCUIApplication) {
    app.activate()
  }
}
