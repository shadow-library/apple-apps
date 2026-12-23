import ShadowUITesting
import XCTest

nonisolated final class AccrueSettingsFlows: XCTestCase {
  @MainActor
  func testShouldKeepTheReminderChoice() throws {
    try Flow(
      id: "accrue.settings.choices", title: "Reminders keep what is chosen", app: "Accrue", tags: ["settings"],
      launch: AccrueLaunch.everythingDefault, devices: [.phone],
      steps: [
        Step("Turn reminders off", expected: "An iPhone reminds until told otherwise, and the choice stays off after the screen is left and opened again.") { context in
          try context.open(.settings)
          try context.press(SettingsAccessibilityID.rootReminders)
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "1", because: "an iPhone reminds unless it is turned off here")
          try context.flip(RemindersAccessibilityID.settingsToggle)
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "0", because: "reminders were turned off")
          try context.goBack()
          try context.press(SettingsAccessibilityID.rootReminders)
        } assertions: { context in
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "0", because: "the choice belongs to this device")
        }
      ]
    ).run(in: self)
  }
}
