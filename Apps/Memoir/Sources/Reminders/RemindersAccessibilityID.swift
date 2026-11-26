import Foundation

nonisolated enum RemindersAccessibilityID {
  static let settingsToggle = "memoir.reminders.settings.toggle"
  static let settingsOpenSystemSettings = "memoir.reminders.settings.open-system-settings"
  static let settingsDenied = "memoir.reminders.settings.denied"
  static let settingsNotDetermined = "memoir.reminders.settings.not-determined"
  static let settingsScheduledCount = "memoir.reminders.settings.scheduled-count"
  static let settingsQuestsPaused = "memoir.reminders.settings.quests-paused"
  static let settingsOmitted = "memoir.reminders.settings.omitted"

  static let fixed: [String] = [
    settingsToggle,
    settingsOpenSystemSettings,
    settingsDenied,
    settingsNotDetermined,
    settingsScheduledCount,
    settingsQuestsPaused,
    settingsOmitted,
  ]
}
