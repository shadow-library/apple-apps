import Foundation

nonisolated enum SettingsAccessibilityID {
  static let adultCancel = "novelforge.settings.adult-confirmation.cancel"
  static let adultConfirm = "novelforge.settings.adult-confirmation.confirm"
  static let aiSettingsAbout = "novelforge.settings.ai-settings.about"
  static let aiSettingsDevices = "novelforge.settings.ai-settings.devices-and-worker"

  static let fixed: [String] = [
    adultCancel,
    adultConfirm,
    aiSettingsAbout,
    aiSettingsDevices,
  ]
}
