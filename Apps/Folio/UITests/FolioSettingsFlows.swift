import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class FolioSettingsFlows: XCTestCase {
  private static let tabCount = 5

  @MainActor
  func testShouldOpenEveryPageOfTheSettings() throws {
    let weekly = SettingsAccessibilityID.schedule(Seeded.template("weekly-review"))
    try Flow(
      id: "folio.settings.pages", title: "Every page of the settings opens and goes back to the list", app: FolioFlows.app, tags: ["settings", "smoke"],
      launch: FolioFlows.workspace, devices: [.phone, .pad], coverageExemptions: .folio,
      steps: [
        Step("Open the settings", expected: "Their pages are listed.") { context in
          try context.waitForLaunch()
          try context.openSettings()
        } assertions: { context in
          for page in ["general", "sync", "data", "recovery", "schedule", "about"] {
            try context.reveal(SettingsAccessibilityID.link(page))
          }
        },
        Step("Open General", expected: "The workspace has a name and the week a first day.") { context in
          try context.press(SettingsAccessibilityID.link("general"))
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.generalName, "Willow House", because: "the workspace is called that")
          try context.requirePresent(SettingsAccessibilityID.generalIcon, because: "the workspace has an icon beside its name")
          try context.requirePresent(SettingsAccessibilityID.generalQuickNote, because: "Quick Note can start with a template")
          try context.requirePresent(SettingsAccessibilityID.generalWeekStart, because: "weeks can start on another day")
        },
        Step("Open Repeating Templates", expected: "The template that repeats is listed.") { context in
          try context.goBack()
          try context.press(SettingsAccessibilityID.link("schedule"))
        } assertions: { context in
          try context.requirePresent(weekly, because: "Weekly Review makes pages by itself")
        },
        // A UI test runs without sync, so the way to another storage ends here: nothing can be connected, and so nothing moved or turned off.
        Step("Open Storage & Sync", expected: "The page opens and leads to the keys, and offers no storage to a test.") { context in
          try context.goBack()
          try context.press(SettingsAccessibilityID.link("sync"))
          try context.press(ShellAccessibilityID.syncSettingsKeys.id)
          try context.waitForAbsence(ShellAccessibilityID.syncSettingsKeys.id)
          try context.goBack()
        } assertions: { context in
          try context.requirePresent(ShellAccessibilityID.syncSettingsKeys.id, because: "Back leaves the keys")
          for id in [ShellAccessibilityID.syncSettingsTurnOn, .syncSettingsMove, .syncSettingsDisconnect, .syncSettingsFailure] {
            try context.requireAbsent(id.id, because: "a UI test has no sync")
          }
        },
        Step("Open Your Data", expected: "Pages can be moved in and out from here, and what the workspace holds is counted.") { context in
          try context.goBack()
          try context.press(SettingsAccessibilityID.link("data"))
        } assertions: { context in
          try context.requirePresent(SettingsAccessibilityID.dataImport, because: "files can be imported")
          try context.requirePresent(SettingsAccessibilityID.dataExport, because: "the workspace can be exported")
          try context.reveal(SettingsAccessibilityID.dataUsageAttachments)
          try context.requireAbsent(SettingsAccessibilityID.link("delete"), because: "a test's workspace is not the owner's to delete")
        },
        Step("Check the workspace", expected: "The check ends and finds nothing wrong.") { context in
          try context.goBack()
          try context.press(SettingsAccessibilityID.link("recovery"))
          try context.pressEnabled(SettingsAccessibilityID.recoveryCheck)
        } assertions: { context in
          try context.requirePresent(SettingsAccessibilityID.recoveryHealthy, because: "nothing is damaged")
          try context.requireAbsent(SettingsAccessibilityID.recoveryPhrase, because: "a workspace without a storage has no key to recover")
        },
        Step("Open About", expected: "It says what leaves the device and offers diagnostics.") { context in
          try context.goBack()
          try context.press(SettingsAccessibilityID.link("about"))
        } assertions: { context in
          try context.reveal(ShellAccessibilityID.aboutDiagnostics.id)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldKeepTheLookAndTheNameThatWereChosen() throws {
    let launch = FolioFlows.launch("workspace", vault: .disk)
    try Flow(
      id: "folio.settings.general", title: "The look of the app and the name of the workspace change and stay", app: FolioFlows.app, tags: ["settings"], launch: launch,
      coverageExemptions: .folio + .settingsTabs,
      steps: [
        // A UI test draws the app in the look its launch asks for, so only the choice is checked here.
        Step("Choose the dark look", expected: "Dark is chosen.") { context in
          try context.waitForLaunch()
          try context.openSettingsPage("general")
          try context.reveal(SettingsAccessibilityID.generalAppearance)
          try context.chooseSegment(2, of: SettingsAccessibilityID.generalAppearance)
        } assertions: { context in
          try context.requireSegment(2, of: SettingsAccessibilityID.generalAppearance, because: "it was just chosen")
        },
        Step("Rename the workspace", expected: "The name is kept once it is typed.") { context in
          try context.reveal(SettingsAccessibilityID.generalName)
          context.placeCaret(atEndOf: context.element(SettingsAccessibilityID.generalName))
          context.write(" North" + FlowContext.returnKey)
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.generalName, "Willow House North", because: "it was typed behind the old name")
        },
        Step("Start the app again", expected: "The look and the name are as they were left.") { context in
          try context.relaunch(with: launch)
          try context.waitForLaunch()
          try context.openSettingsPage("general")
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.generalName, "Willow House North", because: "the name is part of the workspace")
          try context.reveal(SettingsAccessibilityID.generalAppearance)
          try context.requireSegment(2, of: SettingsAccessibilityID.generalAppearance, because: "the look is kept on this device")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldOpenEveryTabOfTheSettingsWindow() throws {
    try Flow(
      id: "folio.settings.window-tabs", title: "The Mac's settings window opens every tab on the workspace that is open", app: FolioFlows.app, tags: ["settings"],
      launch: FolioFlows.workspace, devices: [.mac], coverageExemptions: .folio + .settingsTabs,
      steps: [
        Step("Open the settings", expected: "Command-Comma opens the window with its tabs.", audit: .skip) { context in
          try context.waitForLaunch()
          context.pressKey(",")
          try context.waitUntil("the settings window's \(Self.tabCount) tabs") { context.settingsTabs.count == Self.tabCount }
        } assertions: { context in
          let anchors = [
            SettingsAccessibilityID.generalName, ShellAccessibilityID.syncSettingsKeys.id, SettingsAccessibilityID.dataImport, SettingsAccessibilityID.recoveryCheck,
            ShellAccessibilityID.aboutDiagnostics.id,
          ]
          for (index, anchor) in anchors.enumerated() {
            context.settingsTabs[index].tapOrClick()
            try context.reveal(anchor)
            XCTAssertEqual(context.settingsTabs.count, Self.tabCount, "the window stays open on tab \(index + 1)")
          }
        }
      ]
    ).run(in: self)
  }
}

extension [CoverageExemption] {
  /// SwiftUI applies no `Tab` identifier to the Settings window's toolbar buttons.
  nonisolated static let settingsTabs: [CoverageExemption] = [
    .label("General"), .label("Storage & Sync"), .label("Your Data"), .label("Data Recovery"), .label("About Shadow Folio"),
  ]
}

extension FlowContext {
  /// AppKit's own identifier for the window of SwiftUI's Settings scene.
  private static let macSettingsWindow = "com_apple_SwiftUI_Settings_window"
  private static let macTabs = ["general", "sync", "data", "recovery", "about"]

  /// The tabs of the Mac's settings window, which are found by position.
  fileprivate var settingsTabs: [XCUIElement] {
    app.windows.matching(identifier: Self.macSettingsWindow).firstMatch.toolbars.buttons.allElementsBoundByIndex
  }

  /// The list of the settings, in the last tab of an iPhone and in an iPad's sidebar.
  func openSettings(file: StaticString = #filePath, line: UInt = #line) throws {
    if isPhone {
      try tap(AppAccessibilityID.tab("settings"), file: file, line: line)
      leavePushedScreens()
    } else {
      try showSidebar(file: file, line: line)
      try press(LibraryAccessibilityID.sidebarPlace("settings"), file: file, line: line)
      uncover()
    }
    try waitFor(SettingsAccessibilityID.link("general"), file: file, line: line)
  }

  /// A page of the settings: a tab of the Mac's settings window, and a row of the list elsewhere.
  func openSettingsPage(_ page: String, file: StaticString = #filePath, line: UInt = #line) throws {
    guard device.kind == .mac else {
      try openSettings(file: file, line: line)
      return try press(SettingsAccessibilityID.link(page), file: file, line: line)
    }
    pressKey(",")
    try waitUntil("the settings window's tabs", file: file, line: line) { self.settingsTabs.count == Self.macTabs.count }
    guard let index = Self.macTabs.firstIndex(of: page) else { throw FlowExpectationFailure("The settings window has no tab “\(page)”", file: file, line: line) }
    settingsTabs[index].tapOrClick()
  }
}
