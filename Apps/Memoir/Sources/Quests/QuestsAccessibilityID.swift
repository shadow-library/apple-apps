import Foundation

nonisolated enum QuestsAccessibilityID {
  static let listFilter = "memoir.quests.list.filter"
  static let listNewQuest = "memoir.quests.list.new-quest"
  static let listEmpty = "memoir.quests.list.empty"
  static let listEmptyCreate = "memoir.quests.list.empty-create"
  static let listFailed = "memoir.quests.list.failed"
  static let listFilterNote = "memoir.quests.list.filter-note"
  static let listNoMatches = "memoir.quests.list.no-matches"
  static let listClearSearch = "memoir.quests.list.clear-search"
  static let listInactiveNote = "memoir.quests.list.inactive-note"
  static let listEmptyFilter = "memoir.quests.list.empty-filter"
  static let detailEdit = "memoir.quests.detail.edit"
  static let detailDuplicate = "memoir.quests.detail.duplicate"
  static let detailDelete = "memoir.quests.detail.delete"
  static let detailDeleteDialogConfirm = "memoir.quests.detail.delete-dialog-confirm"
  static let detailDeleteDialogCancel = "memoir.quests.detail.delete-dialog-cancel"
  static let detailFailure = "memoir.quests.detail.failure"
  static let detailFailed = "memoir.quests.detail.failed"
  static let detailNotFound = "memoir.quests.detail.not-found"
  static let detailNotFoundBack = "memoir.quests.detail.not-found-back"
  static let detailKeptAsHistory = "memoir.quests.detail.kept-as-history"
  static let detailLockedPlan = "memoir.quests.detail.locked-plan"
  static let detailTodayStatus = "memoir.quests.detail.today-status"
  static let detailLockedNote = "memoir.quests.detail.locked-note"
  static let builderSave = "memoir.quests.builder.save"
  static let builderName = "memoir.quests.builder.name"
  static let builderCancel = "memoir.quests.builder.cancel"
  static let builderDiscard = "memoir.quests.builder.discard"
  static let builderKeepEditing = "memoir.quests.builder.keep-editing"
  static let builderNameCount = "memoir.quests.builder.name-count"
  static let builderCategory = "memoir.quests.builder.category"
  static let builderAtSetTime = "memoir.quests.builder.at-set-time"
  static let builderTime = "memoir.quests.builder.time"
  static let builderDuration = "memoir.quests.builder.duration"
  static let builderDurationStepper = "memoir.quests.builder.duration-stepper"
  static let builderRepeats = "memoir.quests.builder.repeats"
  static let builderInterval = "memoir.quests.builder.interval"
  static let builderIntervalStepper = "memoir.quests.builder.interval-stepper"
  static let builderThreshold = "memoir.quests.builder.threshold"
  static let builderReminder = "memoir.quests.builder.reminder"
  static let builderReminderLead = "memoir.quests.builder.reminder-lead"
  static let builderAnchorProblem = "memoir.quests.builder.anchor-problem"
  static let builderDurationProblem = "memoir.quests.builder.duration-problem"
  static let builderWeekdaysProblem = "memoir.quests.builder.weekdays-problem"
  static let builderIntervalProblem = "memoir.quests.builder.interval-problem"
  static let builderIssue = "memoir.quests.builder.issue"
  static let builderThresholdPending = "memoir.quests.builder.threshold-pending"
  static let builderFailure = "memoir.quests.builder.failure"
  static let builderWeekEffect = "memoir.quests.builder.week-effect"
  static let builderOverload = "memoir.quests.builder.overload"
  static let builderScheduleLocked = "memoir.quests.builder.schedule-locked"
  static let builderInactive = "memoir.quests.builder.inactive"
  static let builderFailed = "memoir.quests.builder.failed"
  static let builderNotFound = "memoir.quests.builder.not-found"
  static let builderNotFoundBack = "memoir.quests.builder.not-found-back"
  static let builderNameProblem = "memoir.quests.builder.name-problem"
  static let detailStat = "memoir.quests.detail.stat"

  static func listRow(_ key: String) -> String { "memoir.quests.list.row.\(SharedAccessibilityID.slug(key))" }
  static func listRowLocked(_ key: String) -> String { "memoir.quests.list.locked.row.\(SharedAccessibilityID.slug(key))" }
  static func detailHistory(_ key: String) -> String { "memoir.quests.detail.history.row.\(SharedAccessibilityID.slug(key))" }
  static func builderStrictness(_ key: String) -> String { "memoir.quests.builder.strictness.row.\(SharedAccessibilityID.slug(key))" }
  static func builderWeekday(_ key: String) -> String { "memoir.quests.builder.weekday.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    listFilter,
    listNewQuest,
    listEmpty,
    listEmptyCreate,
    listFailed,
    listFilterNote,
    listNoMatches,
    listClearSearch,
    listInactiveNote,
    listEmptyFilter,
    detailEdit,
    detailDuplicate,
    detailDelete,
    detailDeleteDialogConfirm,
    detailDeleteDialogCancel,
    detailFailure,
    detailFailed,
    detailNotFound,
    detailNotFoundBack,
    detailKeptAsHistory,
    detailLockedPlan,
    detailTodayStatus,
    detailLockedNote,
    builderSave,
    builderName,
    builderCancel,
    builderDiscard,
    builderKeepEditing,
    builderNameCount,
    builderCategory,
    builderAtSetTime,
    builderTime,
    builderDuration,
    builderDurationStepper,
    builderRepeats,
    builderInterval,
    builderIntervalStepper,
    builderThreshold,
    builderReminder,
    builderReminderLead,
    builderAnchorProblem,
    builderDurationProblem,
    builderWeekdaysProblem,
    builderIntervalProblem,
    builderIssue,
    builderThresholdPending,
    builderFailure,
    builderWeekEffect,
    builderOverload,
    builderScheduleLocked,
    builderInactive,
    builderFailed,
    builderNotFound,
    builderNotFoundBack,
    builderNameProblem,
    detailStat,
  ]
}
