import Foundation

nonisolated enum SettingsAccessibilityID {
  static let rootLoadFailed = "accrue.settings.root.load-failed"
  static let rootSync = "accrue.settings.root.sync"
  static let rootAi = "accrue.settings.root.ai"
  static let rootReminders = "accrue.settings.root.reminders"
  static let rootAbout = "accrue.settings.root.about"
  static let rootTryDemo = "accrue.settings.root.try-demo"
  static let failureTimeZone = "accrue.settings.failure.time-zone"
  static let failureHomeCurrency = "accrue.settings.failure.home-currency"
  static let failureCurrencies = "accrue.settings.failure.currencies"
  static let windowTabAi = "accrue.settings.window.tab-ai"
  static let windowTabSync = "accrue.settings.window.tab-sync"
  static let windowTabAbout = "accrue.settings.window.tab-about"
  static let moneyTimeZone = "accrue.settings.money.time-zone"
  static let moneyUnknownZone = "accrue.settings.money.unknown-zone"
  static let moneyUnreadable = "accrue.settings.money.unreadable"
  static let moneyHomeCurrency = "accrue.settings.money.home-currency"
  static let moneyCurrencies = "accrue.settings.money.currencies"
  static let moneyFetchRates = "accrue.settings.money.fetch-rates"
  static let bankMessageToggle = "accrue.settings.experimental.bank-messages"
  static let currenciesFailure = "accrue.settings.currencies.failure"
  static let currenciesLoadFailed = "accrue.settings.currencies.load-failed"
  static let timeZoneFailure = "accrue.settings.time-zone.failure"

  static func currenciesToggle(_ key: String) -> String { "accrue.settings.currencies.toggle.row.\(SharedAccessibilityID.slug(key))" }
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
    failureHomeCurrency,
    failureCurrencies,
    windowTabAi,
    windowTabSync,
    windowTabAbout,
    moneyTimeZone,
    moneyUnknownZone,
    moneyUnreadable,
    moneyHomeCurrency,
    moneyCurrencies,
    moneyFetchRates,
    currenciesFailure,
    currenciesLoadFailed,
    timeZoneFailure,
  ]
}
