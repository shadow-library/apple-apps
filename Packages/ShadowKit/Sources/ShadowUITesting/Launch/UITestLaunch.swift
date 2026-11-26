import Foundation
import ShadowCore
import XCTest

/// A flow's launch choices. The run id and the CloudKit zone (`uitest-<run id>`) come from the runner when the flow runs, so no flow names them.
public struct UITestLaunch: Sendable, Equatable {
  public static let localeArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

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
  /// The target application of the UI-test bundle when nil.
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

  public func options(runID: String?) throws(UITestLaunchError) -> UITestLaunchOptions {
    let sync: UITestLaunchOptions.Sync
    switch (self.sync, runID) {
    case (.inert, _): sync = .inert
    case (.cloudKit, let runID?): sync = .cloudKit(zone: Self.zone(forRunID: runID))
    case (.cloudKitPaused, let runID?): sync = .cloudKitPaused(zone: Self.zone(forRunID: runID))
    case (.cloudKit, nil), (.cloudKitPaused, nil): throw .cloudKitWithoutRunID
    }
    return try UITestLaunchOptions(
      scenario: scenario, clock: clock, timeZone: timeZone, vault: vault, runID: runID, sync: sync, appearance: appearance, animations: animations)
  }

  public func arguments(runID: String?) throws(UITestLaunchError) -> [String] { try options(runID: runID).arguments + Self.localeArguments }

  @MainActor
  public func application(runID: String?) throws(UITestLaunchError) -> XCUIApplication {
    let app = bundleIdentifier.map { XCUIApplication(bundleIdentifier: $0) } ?? XCUIApplication()
    app.launchArguments = try arguments(runID: runID)
    return app
  }

  /// Terminates `app` and launches it again with this launch's arguments, as switching to `cloudKitPaused` needs.
  @MainActor
  public func relaunch(_ app: XCUIApplication, runID: String?) throws(UITestLaunchError) {
    let arguments = try arguments(runID: runID)
    app.terminate()
    app.launchArguments = arguments
    app.launch()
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
