import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class ReaderSmokeFlows: XCTestCase {
  @MainActor
  func testShouldLaunchIntoAnEmptyLibrary() throws {
    try Flow(
      id: "reader.smoke.launch", title: "Reader launches into an empty library", app: ReaderFlows.app, tags: ["smoke"], launch: ReaderFlows.empty,
      steps: [
        Step("Launch", expected: "The library opens empty, offering to import a novel.", audit: .skip) { context in
          try context.waitFor(LibraryAccessibilityID.emptyLibrary)
        } assertions: { context in
          try context.requirePresent(LibraryAccessibilityID.emptyImport, because: "an empty library offers an import")
          try context.requireAbsent(LibraryAccessibilityID.welcomeContinue, because: "the scenario already chose where the library lives")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldKeepTheLibraryOnThisDeviceFromTheWelcome() throws {
    var launch = ReaderFlows.welcome
    launch.vault = .disk
    try Flow(
      id: "reader.smoke.welcome", title: "The welcome keeps the library on this device, and is not asked again", app: ReaderFlows.app, tags: ["smoke"],
      launch: launch,
      steps: [
        Step("Launch for the first time", expected: "The welcome says what Shadow Reader does and offers Get Started.") { context in
          try context.waitFor(LibraryAccessibilityID.welcomeTitle)
        } assertions: { context in
          try context.requirePresent(LibraryAccessibilityID.welcomeStart, because: "the welcome goes on with Get Started")
          try context.requireAbsent(LibraryAccessibilityID.welcomeDevice, because: "where the library lives is asked after the introduction")
        },
        Step("Get Started", expected: "The welcome asks where the library lives; iCloud is not offered under a UI test.") { context in
          try context.tap(LibraryAccessibilityID.welcomeStart)
          try context.waitFor(LibraryAccessibilityID.welcomeDevice)
        } assertions: { context in
          try context.requirePresent(LibraryAccessibilityID.welcomeContinue, because: "the welcome goes on with Continue")
        },
        Step("Choose This Device Only", expected: "The library opens empty.") { context in
          try context.tap(LibraryAccessibilityID.welcomeDevice)
          try context.tap(LibraryAccessibilityID.welcomeContinue)
          try context.waitFor(LibraryAccessibilityID.emptyLibrary)
        },
        Step("Relaunch", expected: "The library opens without the welcome.") { context in
          try context.relaunch()
          try context.waitFor(LibraryAccessibilityID.emptyLibrary)
        } assertions: { context in
          try context.requireAbsent(LibraryAccessibilityID.welcomeContinue, because: "this device has answered")
          try context.requireAbsent(LibraryAccessibilityID.welcomeTitle, because: "the welcome shows only on this device's first run")
        },
        Step("Open Settings › Sync", expected: "Sync is off, and is not offered, since sync is inert under a UI test.") { context in
          try context.open("settings")
          try context.tap(SettingsAccessibilityID.sync)
          try context.waitFor(AppAccessibilityID.syncOff)
        } assertions: { context in
          try context.requireAbsent(AppAccessibilityID.syncTurnOn, because: "sync is inert under a UI test")
        },
      ]
    ).run(in: self)
  }
}
