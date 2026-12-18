import Foundation

nonisolated enum OnboardingAccessibilityID {
  static let headerSteps = "accrue.onboarding.header.steps"
  static let headerTitle = "accrue.onboarding.header.title"
  static let welcomeTitle = "accrue.onboarding.welcome.title"
  static let welcomeStart = "accrue.onboarding.welcome.start"
  static let welcomeTryDemo = "accrue.onboarding.welcome.try-demo"
  static let welcomeRestore = "accrue.onboarding.welcome.restore"
  static let welcomeRestoreWaiting = "accrue.onboarding.welcome.restore-waiting"
  static let welcomeContinue = "accrue.onboarding.welcome.continue"
  static let footerBack = "accrue.onboarding.footer.back"
  static let footerContinue = "accrue.onboarding.footer.continue"
  static let footerCreate = "accrue.onboarding.footer.create"
  static let footerNote = "accrue.onboarding.footer.note"
  static let syncHoldArriving = "accrue.onboarding.sync-hold.arriving"
  static let syncHoldAwaitingKey = "accrue.onboarding.sync-hold.awaiting-key"
  static let syncLinkSetUpSync = "accrue.onboarding.sync-link.set-up-sync"
  static let basicsHomeCurrency = "accrue.onboarding.basics.home-currency"
  static let basicsOtherCurrencies = "accrue.onboarding.basics.other-currencies"
  static let basicsTimeZone = "accrue.onboarding.basics.time-zone"
  static let budgetLimit = "accrue.onboarding.budget.limit"
  static let budgetProblem = "accrue.onboarding.budget.problem"
  static let fieldProblem = "accrue.onboarding.field.problem"
  static let readyFailure = "accrue.onboarding.ready.failure"
  static let readyRetry = "accrue.onboarding.ready.retry"
  static let readyHomeCurrency = "accrue.onboarding.ready.home-currency"
  static let readyOtherCurrencies = "accrue.onboarding.ready.other-currencies"
  static let readyTimeZone = "accrue.onboarding.ready.time-zone"
  static let readyHomeBudget = "accrue.onboarding.ready.home-budget"

  static func currencyOther(_ code: String) -> String { "accrue.onboarding.currency.other.row.\(SharedAccessibilityID.slug(code))" }

  static let fixed: [String] = [
    headerSteps,
    headerTitle,
    welcomeTitle,
    welcomeStart,
    welcomeTryDemo,
    welcomeRestore,
    welcomeRestoreWaiting,
    welcomeContinue,
    footerBack,
    footerContinue,
    footerCreate,
    footerNote,
    syncHoldArriving,
    syncHoldAwaitingKey,
    syncLinkSetUpSync,
    basicsHomeCurrency,
    basicsOtherCurrencies,
    basicsTimeZone,
    budgetLimit,
    budgetProblem,
    fieldProblem,
    readyFailure,
    readyRetry,
    readyHomeCurrency,
    readyOtherCurrencies,
    readyTimeZone,
    readyHomeBudget,
  ]
}
