import Foundation

nonisolated enum SettingsAccessibilityID {
  static let adultCancel = "novelforge.settings.adult-confirmation.cancel"
  static let adultConfirm = "novelforge.settings.adult-confirmation.confirm"
  static let adultWithdrawConfirm = "novelforge.settings.adult-confirmation.withdraw-confirm"
  static let adultWithdrawCancel = "novelforge.settings.adult-confirmation.withdraw-cancel"
  static let aiSettingsAbout = "novelforge.settings.ai-settings.about"
  static let aiSettingsDevices = "novelforge.settings.ai-settings.devices-and-worker"

  static let settingsAI = "novelforge.settings.settings.ai"
  static let settingsSync = "novelforge.settings.settings.sync"
  static let settingsAbout = "novelforge.settings.settings.about"
  static let settingsDone = "novelforge.settings.settings.done"

  static let fixed: [String] = [
    settingsAI,
    settingsSync,
    settingsAbout,
    settingsDone,
    adultCancel,
    adultConfirm,
    adultWithdrawConfirm,
    adultWithdrawCancel,
    aiSettingsAbout,
    aiSettingsDevices,
  ]
}
