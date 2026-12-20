import Foundation

nonisolated enum SettingsAccessibilityID {
  static let rootLoadFailed = "accrue.settings.root.load-failed"
  static let rootSync = "accrue.settings.root.sync"
  static let rootAi = "accrue.settings.root.ai"
  static let rootReminders = "accrue.settings.root.reminders"
  static let rootAbout = "accrue.settings.root.about"
  static let rootTryDemo = "accrue.settings.root.try-demo"
  static let failureTimeZone = "accrue.settings.failure.time-zone"
  static let windowTabAi = "accrue.settings.window.tab-ai"
  static let windowTabSync = "accrue.settings.window.tab-sync"
  static let windowTabAbout = "accrue.settings.window.tab-about"
  static let moneyTimeZone = "accrue.settings.money.time-zone"
  static let moneyUnknownZone = "accrue.settings.money.unknown-zone"
  static let moneyUnreadable = "accrue.settings.money.unreadable"
  static let bankMessageToggle = "accrue.settings.experimental.bank-messages"
  static let timeZoneFailure = "accrue.settings.time-zone.failure"

  static func timeZoneRow(_ key: String) -> String { "accrue.settings.time-zone.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    bankMessageToggle,
    rootLoadFailed,
    rootSync,
    rootAi,
    rootReminders,
    rootAbout,
    rootTryDemo,
    failureTimeZone,
    windowTabAi,
    windowTabSync,
    windowTabAbout,
    moneyTimeZone,
    moneyUnknownZone,
    moneyUnreadable,
    timeZoneFailure,
  ]
}
