import Foundation
import XCTest

struct LaunchWindowWatch: Equatable {
  static let missingWindowMessage = "The app launched but opened no window (F-launch-no-window)."

  private(set) var misses = 0

  var timeout: TimeInterval { misses < 2 ? LaunchHealth.windowTimeout : LaunchHealth.repeatedMissTimeout }

  mutating func record(windowAppeared: Bool) { misses = windowAppeared ? 0 : misses + 1 }
}

enum LaunchHealth {
  static let identifiedElementTimeout: TimeInterval = 10
  static let windowTimeout: TimeInterval = 20
  /// Only after two launches in a row showed no window, so one slow launch never shortens the wait.
  static let repeatedMissTimeout: TimeInterval = 3
  /// A healthy launch can show its content a moment before SwiftUI gives the tab buttons their identifiers; the fault leaves them bare for good.
  static let bareTabBarGrace: TimeInterval = 5
  static let tabBarWithoutIdentifiersNote = "the tab bar came up without its identifiers (F-launch-tab-ids)."

  /// Repeats the launch once when `hasBareTabBar` holds; a second bad launch is left to fail the flow.
  static func settle<E: Error>(hasBareTabBar: () -> Bool, relaunch: () throws(E) -> Void) throws(E) -> Bool {
    guard hasBareTabBar() else { return false }
    try relaunch()
    return true
  }

  @MainActor
  static func settle<E: Error>(in app: XCUIApplication, relaunch: () throws(E) -> Void) throws(E) -> Bool {
    try settle(hasBareTabBar: { hasBareTabBar(in: app) }, relaunch: relaunch)
  }

  @MainActor
  static func windowAppears(in app: XCUIApplication, within timeout: TimeInterval) -> Bool {
    #if os(macOS)
      return app.windows.firstMatch.waitForExistence(timeout: timeout)
    #else
      return true
    #endif
  }

  @MainActor
  static func hasBareTabBar(in app: XCUIApplication) -> Bool {
    #if os(macOS)
      return false
    #else
      let identified = app.descendants(matching: .any).matching(NSPredicate(format: "identifier != ''")).firstMatch
      guard identified.waitForExistence(timeout: identifiedElementTimeout) else { return false }
      let bare = app.tabBars.buttons.matching(NSPredicate(format: "identifier == ''")).firstMatch
      return !bare.waitForNonExistence(timeout: bareTabBarGrace)
    #endif
  }
}
