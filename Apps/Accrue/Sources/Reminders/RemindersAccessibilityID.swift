import Foundation

nonisolated enum RemindersAccessibilityID {
  static let settingsToggle = "accrue.reminders.settings.toggle"
  static let settingsOpenSystemSettings = "accrue.reminders.settings.open-system-settings"
  static let settingsDenied = "accrue.reminders.settings.denied"
  static let settingsNotDetermined = "accrue.reminders.settings.not-determined"
  static let settingsScheduledCount = "accrue.reminders.settings.scheduled-count"
  static let settingsOmitted = "accrue.reminders.settings.omitted"
  static let settingsAllow = "accrue.reminders.settings.allow"
  static let overviewCard = "accrue.reminders.overview.card"
  static let overviewAllow = "accrue.reminders.overview.allow"
  static let overviewTurnOff = "accrue.reminders.overview.turn-off"

  static let fixed: [String] = [
    settingsToggle,
    settingsOpenSystemSettings,
    settingsDenied,
    settingsNotDetermined,
    settingsScheduledCount,
    settingsOmitted,
    settingsAllow,
    overviewCard,
    overviewAllow,
    overviewTurnOff,
  ]
}
