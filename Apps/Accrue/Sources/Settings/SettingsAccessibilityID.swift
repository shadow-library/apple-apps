import Foundation

nonisolated enum SettingsAccessibilityID {
  static let rootSync = "accrue.settings.root.sync"
  static let rootAi = "accrue.settings.root.ai"
  static let rootReminders = "accrue.settings.root.reminders"
  static let rootAbout = "accrue.settings.root.about"
  static let rootTryDemo = "accrue.settings.root.try-demo"
  static let windowTabAi = "accrue.settings.window.tab-ai"
  static let windowTabSync = "accrue.settings.window.tab-sync"
  static let windowTabAbout = "accrue.settings.window.tab-about"
  static let bankMessageToggle = "accrue.settings.experimental.bank-messages"

  static let fixed: [String] = [
    bankMessageToggle,
    rootSync,
    rootAi,
    rootReminders,
    rootAbout,
    rootTryDemo,
    windowTabAi,
    windowTabSync,
    windowTabAbout,
  ]
}
