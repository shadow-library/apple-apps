import Foundation

nonisolated enum ReflectAccessibilityID {
  static let historyFilterAll = "memoir.reflect.history.filter-all"
  static let historyFilters = "memoir.reflect.history.filters"
  static let historyNotHeld = "memoir.reflect.history.not-held"
  static let historyLoadFailure = "memoir.reflect.history.load-failure"
  static let historyRetry = "memoir.reflect.history.retry"
  static let historyEmpty = "memoir.reflect.history.empty"
  static let historyNoMatches = "memoir.reflect.history.no-matches"
  static let historyClearFilters = "memoir.reflect.history.clear-filters"
  static let historyPreviousPage = "memoir.reflect.history.previous-page"
  static let historyNextPage = "memoir.reflect.history.next-page"
  static let historyPage = "memoir.reflect.history.page"
  static let historyTotals = "memoir.reflect.history.totals"
  static let historyDetail = "memoir.reflect.history.detail"
  static let historyDetailEmpty = "memoir.reflect.history.detail-empty"
  static let historyDetailFailure = "memoir.reflect.history.detail-failure"
  static let historyDetailMissing = "memoir.reflect.history.detail-missing"
  static let historyDetailOpen = "memoir.reflect.history.detail-open"

  static let insightsPeriod = "memoir.reflect.insights.period"
  static let insightsAsk = "memoir.reflect.insights.ask"
  static let insightsLoadFailure = "memoir.reflect.insights.load-failure"
  static let insightsRetry = "memoir.reflect.insights.retry"
  static let insightsEmpty = "memoir.reflect.insights.empty"
  static let insightsCardByQuest = "memoir.reflect.insights.card-by-quest"
  static let insightsCardByWeekday = "memoir.reflect.insights.card-by-weekday"
  static let insightsCardByMonth = "memoir.reflect.insights.card-by-month"
  static let insightsCardReasons = "memoir.reflect.insights.card-reasons"
  static let insightsCardSpending = "memoir.reflect.insights.card-spending"
  static let insightsCardBody = "memoir.reflect.insights.card-body"
  static let insightsCardYoursAlone = "memoir.reflect.insights.card-yours-alone"

  static let reviewBack = "memoir.reflect.review.back"
  static let reviewContinue = "memoir.reflect.review.continue"
  static let reviewBackToReflection = "memoir.reflect.review.back-to-reflection"
  static let reviewPlanNextWeek = "memoir.reflect.review.plan-next-week"
  static let reviewOpenBoard = "memoir.reflect.review.open-board"
  static let reviewPlanning = "memoir.reflect.review.planning"
  static let reviewGlance = "memoir.reflect.review.glance"
  static let reviewFailure = "memoir.reflect.review.failure"
  static let reviewLoadFailure = "memoir.reflect.review.load-failure"
  static let reviewRetry = "memoir.reflect.review.retry"
  static let reviewMoneyFacts = "memoir.reflect.review.money-facts"
  static let reviewMoneyExpenses = "memoir.reflect.review.money-expenses"
  static let reviewGoal = "memoir.reflect.review.goal"
  static let reviewBodyGap = "memoir.reflect.review.body-gap"
  static let reviewDoneComplete = "memoir.reflect.review.done-complete"
  static let reviewDoneIncomplete = "memoir.reflect.review.done-incomplete"
  static let reviewSummary = "memoir.reflect.review.summary"
  static let recordLoadFailure = "memoir.reflect.record.load-failure"
  static let recordMissing = "memoir.reflect.record.missing"

  static let fixed: [String] = [
    historyFilterAll, historyFilters, historyNotHeld, historyLoadFailure, historyRetry, historyEmpty, historyNoMatches, historyClearFilters,
    historyPreviousPage, historyNextPage, historyPage, historyTotals, historyDetail, historyDetailEmpty, historyDetailFailure, historyDetailMissing,
    historyDetailOpen,
    insightsPeriod, insightsAsk, insightsLoadFailure, insightsRetry, insightsEmpty, insightsCardByQuest, insightsCardByWeekday, insightsCardByMonth,
    insightsCardReasons, insightsCardSpending, insightsCardBody, insightsCardYoursAlone,
    reviewBack, reviewContinue, reviewBackToReflection, reviewPlanNextWeek, reviewOpenBoard, reviewPlanning, reviewGlance, reviewFailure, reviewLoadFailure, reviewRetry,
    reviewMoneyFacts, reviewMoneyExpenses, reviewGoal, reviewBodyGap, reviewDoneComplete, reviewDoneIncomplete, reviewSummary,
    recordLoadFailure, recordMissing,
  ]

  static func historyFilter(_ key: String) -> String { "memoir.reflect.history.filter.\(slug(key))" }
  static func historyRow(_ key: String) -> String { "memoir.reflect.history.row.\(slug(key))" }
  static func insightsKPI(_ key: String) -> String { "memoir.reflect.insights.kpi.\(slug(key))" }
  static func reviewStep(_ key: String) -> String { "memoir.reflect.review.step.\(slug(key))" }
  static func reviewKeptQuest(_ key: String) -> String { "memoir.reflect.review.kept.row.\(slug(key))" }
  static func reviewAnswer(_ key: String) -> String { "memoir.reflect.review.answer.\(slug(key))" }

  private static func slug(_ key: String) -> String {
    String(String.UnicodeScalarView(key.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? $0 : "-" }))
  }
}
