import ShadowUITesting
import XCTest

nonisolated final class AccrueSettingsFlows: XCTestCase {
  @MainActor
  func testShouldKeepTimeZoneAndReminderChoices() throws {
    try Flow(
      id: "accrue.settings.choices", title: "The time zone and reminders keep what is chosen", app: "Accrue", tags: ["settings"],
      launch: AccrueLaunch.everythingDefault, devices: [.phone],
      steps: [
        Step("Choose Brussels", expected: "The list opens at Berlin, and choosing Brussels returns to Settings.") { context in
          try context.open(.settings)
          try context.press(SettingsAccessibilityID.moneyTimeZone)
          try context.requireSelected(SettingsAccessibilityID.timeZoneRow("Europe/Berlin"))
          try context.press(SettingsAccessibilityID.timeZoneRow("Europe/Brussels"))
          try context.waitForAbsence(SettingsAccessibilityID.timeZoneRow("Europe/Brussels"))
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.moneyTimeZone, containing: "Brussels", because: "the account's days follow the chosen time zone")
        },
        Step("Turn reminders off", expected: "An iPhone reminds until told otherwise, and the choice stays off after the screen is left and opened again.") { context in
          try context.press(SettingsAccessibilityID.rootReminders)
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "1", because: "an iPhone reminds unless it is turned off here")
          try context.flip(RemindersAccessibilityID.settingsToggle)
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "0", because: "reminders were turned off")
          try context.goBack()
          try context.press(SettingsAccessibilityID.rootReminders)
        } assertions: { context in
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "0", because: "the choice belongs to this device")
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  fileprivate func requireSelected(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to be selected", file: file, line: line) { self.element(identifier).isSelected }
  }
}
