import Foundation

nonisolated enum PlanAccessibilityID {
  static let toolbarWeeklyReview = "memoir.plan.toolbar.weekly-review"
  static let controlsScope = "memoir.plan.controls.scope"
  static let controlsPrevious = "memoir.plan.controls.previous"
  static let controlsNext = "memoir.plan.controls.next"
  static let controlsToday = "memoir.plan.controls.today"
  static let lockToggle = "memoir.plan.lock.toggle"
  static let lockReason = "memoir.plan.lock.reason"
  static let lockNotThisWeek = "memoir.plan.lock.not-this-week"
  static let lockCapacityWarning = "memoir.plan.lock.capacity-warning"
  static let failureCard = "memoir.plan.failure.card"
  static let emptyState = "memoir.plan.empty.state"
  static let emptyNewQuest = "memoir.plan.empty.new-quest"
  static let loadFailed = "memoir.plan.load.failed"
  static let carryOverCard = "memoir.plan.carry-over.card"
  static let carryOverReview = "memoir.plan.carry-over.review"
  static let crownCard = "memoir.plan.crown.card"
  static let rescheduleCard = "memoir.plan.reschedule.card"
  static let glanceCard = "memoir.plan.glance.card"

  static func dayCard(_ key: String) -> String { "memoir.plan.day.card.row.\(SharedAccessibilityID.slug(key))" }
  static func dayLocked(_ key: String) -> String { "memoir.plan.day.locked.row.\(SharedAccessibilityID.slug(key))" }
  static func dayQuest(_ key: String) -> String { "memoir.plan.day.quest.row.\(SharedAccessibilityID.slug(key))" }
  static func monthCell(_ key: String) -> String { "memoir.plan.month.cell.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    toolbarWeeklyReview,
    controlsScope,
    controlsPrevious,
    controlsNext,
    controlsToday,
    lockToggle,
    lockReason,
    lockNotThisWeek,
    lockCapacityWarning,
    failureCard,
    emptyState,
    emptyNewQuest,
    loadFailed,
    carryOverCard,
    carryOverReview,
    crownCard,
    rescheduleCard,
    glanceCard,
  ]
}
