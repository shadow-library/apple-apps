import Foundation

nonisolated enum RemindersAccessibilityID {
  static let settingsToggle = "accrue.reminders.settings.toggle"
  static let settingsOpenSystemSettings = "accrue.reminders.settings.open-system-settings"
  static let settingsDenied = "accrue.reminders.settings.denied"
  static let settingsNotDetermined = "accrue.reminders.settings.not-determined"
  static let settingsScheduledCount = "accrue.reminders.settings.scheduled-count"
  static let settingsOmitted = "accrue.reminders.settings.omitted"

  static let fixed: [String] = [
    settingsToggle,
    settingsOpenSystemSettings,
    settingsDenied,
    settingsNotDetermined,
    settingsScheduledCount,
    settingsOmitted,
  ]
}
