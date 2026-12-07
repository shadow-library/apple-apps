import Foundation

nonisolated enum OnboardingAccessibilityID {
  static let headerSteps = "memoir.onboarding.header.steps"
  static let headerTitle = "memoir.onboarding.header.title"
  static let welcomeTitle = "memoir.onboarding.welcome.title"
  static let welcomeStart = "memoir.onboarding.welcome.start"
  static let welcomeTryDemo = "memoir.onboarding.welcome.try-demo"
  static let welcomeRestore = "memoir.onboarding.welcome.restore"
  static let welcomeRestoreWaiting = "memoir.onboarding.welcome.restore-waiting"
  static let welcomeContinue = "memoir.onboarding.welcome.continue"
  static let unfinishedRestoreErase = "memoir.onboarding.unfinished-restore.erase"
  static let unfinishedRestoreFailure = "memoir.onboarding.unfinished-restore.failure"
  static let footerBack = "memoir.onboarding.footer.back"
  static let footerContinue = "memoir.onboarding.footer.continue"
  static let footerCreate = "memoir.onboarding.footer.create"
  static let footerNote = "memoir.onboarding.footer.note"
  static let syncHoldArriving = "memoir.onboarding.sync-hold.arriving"
  static let syncHoldAwaitingKey = "memoir.onboarding.sync-hold.awaiting-key"
  static let syncLinkSetUpSync = "memoir.onboarding.sync-link.set-up-sync"
  static let purposeCustom = "memoir.onboarding.purpose.custom"
  static let dayWake = "memoir.onboarding.day.wake"
  static let daySleep = "memoir.onboarding.day.sleep"
  static let daySleepProblem = "memoir.onboarding.day.sleep-problem"
  static let dayTimeZone = "memoir.onboarding.day.time-zone"
  static let currencyHome = "memoir.onboarding.currency.home"
  static let currencyOthers = "memoir.onboarding.currency.others"
  static let budgetLimit = "memoir.onboarding.budget.limit"
  static let budgetProblem = "memoir.onboarding.budget.problem"
  static let questName = "memoir.onboarding.quest.name"
  static let questNameProblem = "memoir.onboarding.quest.name-problem"
  static let scheduleRecurrence = "memoir.onboarding.schedule.recurrence"
  static let scheduleTimesPerWeek = "memoir.onboarding.schedule.times-per-week"
  static let scheduleDaysProblem = "memoir.onboarding.schedule.days-problem"
  static let strictnessStartTime = "memoir.onboarding.strictness.start-time"
  static let strictnessChooseStartTime = "memoir.onboarding.strictness.choose-start-time"
  static let strictnessStartTimeProblem = "memoir.onboarding.strictness.start-time-problem"
  static let readyFailure = "memoir.onboarding.ready.failure"
  static let readyRetry = "memoir.onboarding.ready.retry"
  static let readyQuestName = "memoir.onboarding.ready.quest-name"
  static let fieldProblem = "memoir.onboarding.field.problem"
  static let readyFirstOccurrence = "memoir.onboarding.ready.first-occurrence"
  static let readyReward = "memoir.onboarding.ready.reward"
  static let readyIfYouMiss = "memoir.onboarding.ready.if-you-miss"
  static let readyWhatShows = "memoir.onboarding.ready.what-shows"
  static let readyHomeCurrency = "memoir.onboarding.ready.home-currency"
  static let readyHomeBudget = "memoir.onboarding.ready.home-budget"
  static let unfinishedRestoreCallout = "memoir.onboarding.unfinished-restore.callout"
  static let scheduleShieldsNote = "memoir.onboarding.schedule.shields-note"
  static let readyStat = "memoir.onboarding.ready.stat"

  static func purposePreset(_ key: String) -> String { "memoir.onboarding.purpose.preset.row.\(SharedAccessibilityID.slug(key))" }
  static func purposeProblem(_ reason: String) -> String { "memoir.onboarding.purpose.problem.row.\(SharedAccessibilityID.slug(reason))" }
  static func purposeModule(_ key: String) -> String { "memoir.onboarding.purpose.module.row.\(SharedAccessibilityID.slug(key))" }
  static func questExample(_ key: String) -> String { "memoir.onboarding.quest.example.row.\(SharedAccessibilityID.slug(key))" }
  static func questStat(_ key: String) -> String { "memoir.onboarding.quest.stat.row.\(SharedAccessibilityID.slug(key))" }
  static func scheduleDay(_ key: String) -> String { "memoir.onboarding.schedule.day.row.\(SharedAccessibilityID.slug(key))" }
  static func currencyOther(_ code: String) -> String { "memoir.onboarding.currency.other.row.\(SharedAccessibilityID.slug(code))" }
  static func strictnessOption(_ key: String) -> String { "memoir.onboarding.strictness.option.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    headerSteps,
    headerTitle,
    welcomeTitle,
    welcomeStart,
    welcomeTryDemo,
    welcomeRestore,
    welcomeRestoreWaiting,
    welcomeContinue,
    unfinishedRestoreErase,
    unfinishedRestoreFailure,
    footerBack,
    footerContinue,
    footerCreate,
    footerNote,
    syncHoldArriving,
    syncHoldAwaitingKey,
    syncLinkSetUpSync,
    purposeCustom,
    dayWake,
    daySleep,
    daySleepProblem,
    dayTimeZone,
    currencyHome,
    currencyOthers,
    budgetLimit,
    budgetProblem,
    questName,
    questNameProblem,
    scheduleRecurrence,
    scheduleTimesPerWeek,
    scheduleDaysProblem,
    strictnessStartTime,
    strictnessChooseStartTime,
    strictnessStartTimeProblem,
    readyFailure,
    readyRetry,
    readyQuestName,
    fieldProblem,
    readyFirstOccurrence,
    readyReward,
    readyIfYouMiss,
    readyWhatShows,
    readyHomeCurrency,
    readyHomeBudget,
    unfinishedRestoreCallout,
    scheduleShieldsNote,
    readyStat,
  ]
}
