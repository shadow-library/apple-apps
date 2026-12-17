import Foundation

nonisolated enum SettingsAccessibilityID {
  static let rootLoadFailed = "memoir.settings.root.load-failed"
  static let rootFeatures = "memoir.settings.root.features"
  static let rootSync = "memoir.settings.root.sync"
  static let rootAi = "memoir.settings.root.ai"
  static let rootReminders = "memoir.settings.root.reminders"
  static let rootAbout = "memoir.settings.root.about"
  static let rootTryDemo = "memoir.settings.root.try-demo"
  static let failureTitle = "memoir.settings.failure.title"
  static let failureWeekStart = "memoir.settings.failure.week-start"
  static let failureSchedule = "memoir.settings.failure.schedule"
  static let failureTimeZone = "memoir.settings.failure.time-zone"
  static let failureIntensity = "memoir.settings.failure.intensity"
  static let failureHomeCurrency = "memoir.settings.failure.home-currency"
  static let failureCurrencies = "memoir.settings.failure.currencies"
  static let profileDisplayedTitle = "memoir.settings.profile.displayed-title"
  static let windowTabFeatures = "memoir.settings.window.tab-features"
  static let windowTabAi = "memoir.settings.window.tab-ai"
  static let windowTabSync = "memoir.settings.window.tab-sync"
  static let windowTabAbout = "memoir.settings.window.tab-about"
  static let dayWake = "memoir.settings.day.wake"
  static let daySleep = "memoir.settings.day.sleep"
  static let dayScheduleProblem = "memoir.settings.day.schedule-problem"
  static let dayWeekStart = "memoir.settings.day.week-start"
  static let dayTimeZone = "memoir.settings.day.time-zone"
  static let dayIntensity = "memoir.settings.day.intensity"
  static let dayUnknownZone = "memoir.settings.day.unknown-zone"
  static let dayUnreadable = "memoir.settings.day.unreadable"
  static let moneyHomeCurrency = "memoir.settings.money.home-currency"
  static let moneyBudgets = "memoir.settings.money.budgets"
  static let moneyCurrencies = "memoir.settings.money.currencies"
  static let moneyFetchRates = "memoir.settings.money.fetch-rates"
  static let bankMessageToggle = "memoir.settings.experimental.bank-messages"
  static let featuresHomeCurrency = "memoir.settings.features.home-currency"
  static let featuresPauseConfirm = "memoir.settings.features.pause-confirm"
  static let featuresPauseCancel = "memoir.settings.features.pause-cancel"
  static let featuresUnreadable = "memoir.settings.features.unreadable"
  static let featuresLoadFailed = "memoir.settings.features.load-failed"
  static let featuresFailure = "memoir.settings.features.failure"
  static let currenciesFailure = "memoir.settings.currencies.failure"
  static let currenciesLoadFailed = "memoir.settings.currencies.load-failed"
  static let timeZoneFailure = "memoir.settings.time-zone.failure"
  static let featuresHomeCurrencyNote = "memoir.settings.features.home-currency-note"

  static func featuresToggle(_ key: String) -> String { "memoir.settings.features.toggle.row.\(SharedAccessibilityID.slug(key))" }
  static func currenciesToggle(_ key: String) -> String { "memoir.settings.currencies.toggle.row.\(SharedAccessibilityID.slug(key))" }
  static func timeZoneRow(_ key: String) -> String { "memoir.settings.time-zone.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    bankMessageToggle,
    rootLoadFailed,
    rootFeatures,
    rootSync,
    rootAi,
    rootReminders,
    rootAbout,
    rootTryDemo,
    failureTitle,
    failureWeekStart,
    failureSchedule,
    failureTimeZone,
    failureIntensity,
    failureHomeCurrency,
    failureCurrencies,
    profileDisplayedTitle,
    windowTabFeatures,
    windowTabAi,
    windowTabSync,
    windowTabAbout,
    dayWake,
    daySleep,
    dayScheduleProblem,
    dayWeekStart,
    dayTimeZone,
    dayIntensity,
    dayUnknownZone,
    dayUnreadable,
    moneyHomeCurrency,
    moneyBudgets,
    moneyCurrencies,
    moneyFetchRates,
    featuresHomeCurrency,
    featuresPauseConfirm,
    featuresPauseCancel,
    featuresUnreadable,
    featuresLoadFailed,
    featuresFailure,
    currenciesFailure,
    currenciesLoadFailed,
    timeZoneFailure,
    featuresHomeCurrencyNote,
  ]
}
