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
  static let basicsCurrency = "accrue.onboarding.basics.currency"
  static let basicsTimeZone = "accrue.onboarding.basics.time-zone"
  static let budgetLimit = "accrue.onboarding.budget.limit"
  static let budgetProblem = "accrue.onboarding.budget.problem"
  static let fieldProblem = "accrue.onboarding.field.problem"
  static let readyFailure = "accrue.onboarding.ready.failure"
  static let readyRetry = "accrue.onboarding.ready.retry"
  static let readyCurrency = "accrue.onboarding.ready.currency"
  static let readyTimeZone = "accrue.onboarding.ready.time-zone"
  static let readyBudget = "accrue.onboarding.ready.budget"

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
    basicsCurrency,
    basicsTimeZone,
    budgetLimit,
    budgetProblem,
    fieldProblem,
    readyFailure,
    readyRetry,
    readyCurrency,
    readyTimeZone,
    readyBudget,
  ]
}
