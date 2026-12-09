import Foundation

nonisolated enum TodayAccessibilityID {
  static let screenFailed = "memoir.today.screen.failed"
  static let screenRetry = "memoir.today.screen.retry"
  static let screenDayName = "memoir.today.screen.day-name"
  static let noticeUnknownZone = "memoir.today.notice.unknown-zone"
  static let noticeNeedsAppUpdate = "memoir.today.notice.needs-app-update"
  static let noticePurchaseWithdrawn = "memoir.today.notice.purchase-withdrawn"
  static let heroCardCard = "memoir.today.hero-card.card"
  static let heroCardLevel = "memoir.today.hero-card.level"
  static let heroCardCoins = "memoir.today.hero-card.coins"
  static let heroCardHp = "memoir.today.hero-card.hp"
  static let heroCardCrown = "memoir.today.hero-card.crown"
  static let heroCardMomentum = "memoir.today.hero-card.momentum"
  static let heroCardMoneyStreak = "memoir.today.hero-card.money-streak"
  static let heroCardSettling = "memoir.today.hero-card.settling"
  static let heroCardSavingStreak = "memoir.today.hero-card.saving-streak"
  static let heroCardDebuff = "memoir.today.hero-card.debuff"
  static let heroCardHomeDanger = "memoir.today.hero-card.home-danger"
  static let heroCardHeroLink = "memoir.today.hero-card.hero-link"
  static let comingBackSeeRecoveryChoices = "memoir.today.coming-back.see-recovery-choices"
  static let comingBackSeeTheWeek = "memoir.today.coming-back.see-the-week"
  static let recoveryCard = "memoir.today.recovery.card"
  static let recoveryState = "memoir.today.recovery.state"
  static let recoveryKeep = "memoir.today.recovery.keep"
  static let recoverySheet = "memoir.today.recovery.sheet"
  static let recoveryReflection = "memoir.today.recovery.reflection"
  static let recoveryProblem = "memoir.today.recovery.problem"
  static let nothingDueCard = "memoir.today.nothing-due.card"
  static let nothingDueSeeTheWeek = "memoir.today.nothing-due.see-the-week"
  static let firstDayCard = "memoir.today.first-day.card"
  static let firstDayCreateQuest = "memoir.today.first-day.create-quest"
  static let firstDayLogSideQuest = "memoir.today.first-day.log-side-quest"
  static let dayEndCard = "memoir.today.day-end.card"
  static let dayEndWriteJournal = "memoir.today.day-end.write-journal"
  static let dayEndPlanTomorrow = "memoir.today.day-end.plan-tomorrow"
  static let questsTally = "memoir.today.quests.tally"
  static let questsWakeNote = "memoir.today.quests.wake-note"
  static let questsLockActive = "memoir.today.quests.lock-active"
  static let questsLockBroken = "memoir.today.quests.lock-broken"
  static let questsCapacity = "memoir.today.quests.capacity"
  static let railStreaksAll = "memoir.today.rail.streaks-all"
  static let railStreaksEmpty = "memoir.today.rail.streaks-empty"
  static let railUpcomingEmpty = "memoir.today.rail.upcoming-empty"
  static let actionSheetProblem = "memoir.today.action-sheet.problem"
  static let actionSheetNote = "memoir.today.action-sheet.note"
  static let actionSheetTime = "memoir.today.action-sheet.time"
  static let actionSheetCapMoveAnyway = "memoir.today.action-sheet.cap-move-anyway"
  static let actionSheetCapKeepPlan = "memoir.today.action-sheet.cap-keep-plan"
  static let actionSheetMissing = "memoir.today.action-sheet.missing"
  static let toastUndo = "memoir.today.toast.undo"
  static let actionSheetMissingClose = "memoir.today.action-sheet.missing-close"
  static let actionSheetClose = "memoir.today.action-sheet.close"
  static let actionSheetCancel = "memoir.today.action-sheet.cancel"
  static let actionSheetKeepToday = "memoir.today.action-sheet.keep-today"
  static let actionSheetRescheduleCancel = "memoir.today.action-sheet.reschedule-cancel"
  static let actionSheetPartialConfirm = "memoir.today.action-sheet.partial-confirm"
  static let actionSheetSkipConfirm = "memoir.today.action-sheet.skip-confirm"
  static let actionSheetPostponeConfirm = "memoir.today.action-sheet.postpone-confirm"
  static let actionSheetRescheduleConfirm = "memoir.today.action-sheet.reschedule-confirm"
  static let actionSheetAttachReasonConfirm = "memoir.today.action-sheet.attach-reason-confirm"
  static let recoveryCancel = "memoir.today.recovery.cancel"
  static let recoveryConfirm = "memoir.today.recovery.confirm"
  static let presetsCard = "memoir.today.presets.card"
  static let presetsRelogNote = "memoir.today.presets.relog-note"
  static let presetsFailure = "memoir.today.presets.failure"

  static func comingBackCard(_ key: String) -> String { "memoir.today.coming-back.card.row.\(SharedAccessibilityID.slug(key))" }
  static func questsRowCheck(_ key: String) -> String { "memoir.today.quests.check.row.\(SharedAccessibilityID.slug(key))" }
  static func questsRowOpen(_ key: String) -> String { "memoir.today.quests.open.row.\(SharedAccessibilityID.slug(key))" }
  static func questsRowActions(_ key: String) -> String { "memoir.today.quests.actions.row.\(SharedAccessibilityID.slug(key))" }
  static func questsRowContextActions(_ key: String) -> String { "memoir.today.quests.context-actions.row.\(SharedAccessibilityID.slug(key))" }
  static func questsRowState(_ key: String) -> String { "memoir.today.quests.state.row.\(SharedAccessibilityID.slug(key))" }
  static func questsRowLocked(_ key: String) -> String { "memoir.today.quests.locked.row.\(SharedAccessibilityID.slug(key))" }
  static func questsRowUnsaved(_ key: String) -> String { "memoir.today.quests.unsaved.row.\(SharedAccessibilityID.slug(key))" }
  static func railStreak(_ key: String) -> String { "memoir.today.rail.streak.row.\(SharedAccessibilityID.slug(key))" }
  static func railUpcoming(_ key: String) -> String { "memoir.today.rail.upcoming.row.\(SharedAccessibilityID.slug(key))" }
  static func actionSheetMenu(_ key: String) -> String { "memoir.today.action-sheet.menu.row.\(SharedAccessibilityID.slug(key))" }
  static func actionSheetStep(_ key: String) -> String { "memoir.today.action-sheet.step.row.\(SharedAccessibilityID.slug(key))" }
  static func actionSheetReason(_ key: String) -> String { "memoir.today.action-sheet.reason.row.\(SharedAccessibilityID.slug(key))" }
  static func presetsChip(_ key: String) -> String { "memoir.today.presets.chip.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    screenFailed,
    screenRetry,
    screenDayName,
    noticeUnknownZone,
    noticeNeedsAppUpdate,
    noticePurchaseWithdrawn,
    heroCardCard,
    heroCardLevel,
    heroCardCoins,
    heroCardHp,
    heroCardCrown,
    heroCardMomentum,
    heroCardMoneyStreak,
    heroCardSettling,
    heroCardSavingStreak,
    heroCardDebuff,
    heroCardHomeDanger,
    heroCardHeroLink,
    comingBackSeeRecoveryChoices,
    comingBackSeeTheWeek,
    recoveryCard,
    recoveryState,
    recoveryKeep,
    recoverySheet,
    recoveryReflection,
    recoveryProblem,
    nothingDueCard,
    nothingDueSeeTheWeek,
    firstDayCard,
    firstDayCreateQuest,
    firstDayLogSideQuest,
    dayEndCard,
    dayEndWriteJournal,
    dayEndPlanTomorrow,
    questsTally,
    questsWakeNote,
    questsLockActive,
    questsLockBroken,
    questsCapacity,
    railStreaksAll,
    railStreaksEmpty,
    railUpcomingEmpty,
    actionSheetProblem,
    actionSheetNote,
    actionSheetTime,
    actionSheetCapMoveAnyway,
    actionSheetCapKeepPlan,
    actionSheetMissing,
    toastUndo,
    actionSheetMissingClose,
    actionSheetClose,
    actionSheetCancel,
    actionSheetKeepToday,
    actionSheetRescheduleCancel,
    actionSheetPartialConfirm,
    actionSheetSkipConfirm,
    actionSheetPostponeConfirm,
    actionSheetRescheduleConfirm,
    actionSheetAttachReasonConfirm,
    recoveryCancel,
    recoveryConfirm,
    presetsCard,
    presetsRelogNote,
    presetsFailure,
  ]
}
