import Foundation
import XCTest

enum LaunchHealth {
  static let identifiedElementTimeout: TimeInterval = 10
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
