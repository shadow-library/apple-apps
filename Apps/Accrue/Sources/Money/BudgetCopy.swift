import AccrueCore
import Foundation

/// The budgets' words, localized in `Money.xcstrings`.
enum BudgetCopy {
  static var deleted: String { String(localized: "A deleted budget", table: "Money") }

  static func name(of budget: LiveBudget) -> String {
    name(of: budget.record)
  }

  static func name(of budget: BudgetRecord) -> String {
    budget.name ?? monthlyName(budget.currency)
  }

  /// What a monthly budget is called until the owner names it: its currency.
  static func monthlyName(_ currency: CurrencyCode, locale: Locale = .current) -> String {
    locale.localizedString(forCurrencyCode: currency.code) ?? currency.code
  }

  static func kind(_ period: BudgetPeriodKind, locale: Locale) -> String {
    switch period {
    case .monthly: String(localized: "Monthly", table: "Money")
    case .trip(let from, let through): String(localized: "Trip, \(dates(from, through, locale: locale))", table: "Money")
    }
  }

  static func headline(leftMinor: Int64?, spentMinor: Int64, currency: CurrencyCode, locale: Locale) -> String {
    guard let leftMinor else { return String(localized: "\(MoneyText.formatted(spentMinor, currency, locale: locale)) spent", table: "Money") }
    guard leftMinor < 0 else { return String(localized: "\(MoneyText.formatted(leftMinor, currency, locale: locale)) left", table: "Money") }
    return String(localized: "\(MoneyText.formatted(Int64(clamping: -Int128(leftMinor)), currency, locale: locale)) over", table: "Money")
  }

  static func dates(_ from: LocalDate, _ through: LocalDate, locale: Locale) -> String {
    let showsYear = from.year != through.year
    return "\(MoneyDates.text(from, locale: locale, showsYear: showsYear)) – \(MoneyDates.text(through, locale: locale))"
  }

  /// Why an expense or a subscription's next charge counts in its budget, as the assignment rule decided.
  static func reason(_ reason: BudgetAssignment.Reason, currency: CurrencyCode) -> String {
    switch reason {
    case .expenseOverride: String(localized: "You chose this budget.", table: "Money")
    case .subscriptionOverride: String(localized: "Its subscription counts every charge here.", table: "Money")
    case .trip: String(localized: "The trip covers this date and is in \(currency.code).", table: "Money")
    case .monthly: String(localized: "It’s the monthly budget for \(currency.code).", table: "Money")
    }
  }

  /// Said wherever something in `currency` has no budget to count in.
  static func missingBudget(_ currency: CurrencyCode) -> String {
    String(localized: "You have no budget in \(currency.code). Add one in Budgets first.", table: "Money")
  }

  /// A closed period keeps its figures whatever happens to its expenses; said wherever one is about to change.
  static func closedPeriod(_ key: PeriodCloseKey, budget: LiveBudget?, locale: Locale) -> String {
    let period = budget.flatMap { $0.record.period == .monthly ? nil : name(of: $0) } ?? MoneyDates.month(key.periodStart, locale: locale)
    return String(localized: "\(period) has closed, so this won’t change its budget or what it added to savings.", table: "Money")
  }

  /// What a limit reduced for the days on a trip was reduced from, and for how many days; nil while nothing reduces it.
  static func reduction(_ limit: BudgetLimit, currency: CurrencyCode, locale: Locale) -> String? {
    guard limit.isReduced else { return nil }
    return String(localized: "Reduced from \(MoneyText.formatted(limit.fullMinor, currency, locale: locale)) for \(limit.tripDays) days on a trip", table: "Money")
  }

  /// Why a closed month's figures differ from the expenses listed for it; nil while they agree.
  static func changedSinceClose(_ standing: BudgetMonthStanding, locale: Locale) -> String? {
    let changed = standing.changedSinceCloseMinor
    guard changed != 0 else { return nil }
    let amount = MoneyText.formatted(Int64(clamping: changed.magnitude), standing.budget.currency, locale: locale)
    return changed > 0
      ? String(localized: "\(amount) logged after it closed, not counted here", table: "Money")
      : String(localized: "\(amount) taken off after it closed, still counted here", table: "Money")
  }

  static func phase(_ standing: BudgetPeriodStanding, locale: Locale) -> String {
    switch standing.phase {
    case .upcoming(let days): String(localized: "Starts in \(days) days", table: "Money")
    case .current(_, let days) where standing.budget.record.period == .monthly: MoneyNotes.daysLeft(days)
    case .current(_, let days): String(localized: "\(days) days left of the trip", table: "Money")
    case .ended: String(localized: "Ended \(MoneyDates.text(standing.period.end, locale: locale))", table: "Money")
    }
  }

  nonisolated static func financeError(_ error: any Error) -> FinanceError? {
    switch error {
    case let error as FinanceError: error
    case AccrueWriteError.finance(let error): error
    default: nil
    }
  }
}

/// How a standing's pace reads: a word, its intent, and a symbol that says it without colour.
enum BudgetTone: Equatable, Sendable {
  case neutral
  case success
  case warning
  case danger

  var symbol: String? {
    switch self {
    case .neutral: nil
    case .success: "checkmark.circle.fill"
    case .warning: "exclamationmark.triangle.fill"
    case .danger: "exclamationmark.octagon.fill"
    }
  }
}

/// One budget's row: what it spent against its limit in its own currency, its pace, and what else the owner should know about it.
struct BudgetRowContent: Equatable, Identifiable, Sendable {
  let id: UUID
  let title: String
  let kind: String
  /// What is left of the limit, or how far past it the spending is; without a limit, what was spent.
  let headline: String
  let amount: String
  /// The limit beside the headline; nil without one.
  let limit: String?
  let badge: String
  let status: String
  let tone: BudgetTone
  let details: [String]
  /// The share of the limit spent, capped at the whole; nil without a limit.
  let progress: Double?

  init(_ standing: BudgetPeriodStanding, locale: Locale) {
    let currency = standing.budget.currency
    let money = { (minor: Int64) in MoneyText.formatted(minor, currency, locale: locale) }
    let spent = money(standing.spend.spentMinor)
    id = standing.id
    title = BudgetCopy.name(of: standing.budget)
    kind = [BudgetCopy.kind(standing.budget.record.period, locale: locale), currency.code].joined(separator: " · ")
    headline = BudgetCopy.headline(leftMinor: standing.leftMinor, spentMinor: standing.spend.spentMinor, currency: currency, locale: locale)
    if let limit = standing.limitMinor {
      amount = String(localized: "\(spent) of \(money(limit))", table: "Money")
      self.limit = String(localized: "of \(money(limit))", table: "Money")
      progress = limit > 0 ? min(1, Double(standing.spend.spentMinor) / Double(limit)) : (standing.spend.spentMinor > 0 ? 1 : 0)
    } else {
      amount = String(localized: "\(spent) spent", table: "Money")
      limit = nil
      progress = nil
    }
    switch (standing.phase, standing.pace) {
    case (_, .noLimit):
      status = String(localized: "No limit set", table: "Money")
      badge = String(localized: "No limit", table: "Money")
      tone = .neutral
    case (.ended, .over(let by)):
      status = String(localized: "Finished over by \(money(by))", table: "Money")
      badge = String(localized: "Over", table: "Money")
      tone = .warning
    case (.ended, _):
      status = String(localized: "Finished within budget", table: "Money")
      badge = String(localized: "Within budget", table: "Money")
      tone = .neutral
    case (_, .onTrack):
      status = String(localized: "On track", table: "Money")
      badge = String(localized: "On track", table: "Money")
      tone = .success
    case (_, .atRisk(.mostlySpent)):
      status = String(localized: "At risk: mostly spent", table: "Money")
      badge = String(localized: "At risk", table: "Money")
      tone = .warning
    case (_, .atRisk(.projectedOver)):
      status = String(localized: "At risk: on pace to go over", table: "Money")
      badge = String(localized: "At risk", table: "Money")
      tone = .warning
    case (_, .over(let by)):
      status = String(localized: "Over by \(money(by))", table: "Money")
      badge = String(localized: "Over", table: "Money")
      tone = .danger
    }
    var details = [BudgetCopy.phase(standing, locale: locale)]
    if let limit = standing.limit, let reduction = BudgetCopy.reduction(limit, currency: currency, locale: locale) { details.append(reduction) }
    if case .atRisk(.projectedOver) = standing.pace, let projected = standing.projectedMinor {
      details.append(String(localized: "On pace for \(money(projected))", table: "Money"))
    }
    if let safe = standing.safePerDayMinor {
      switch standing.phase {
      case .upcoming: details.append(String(localized: "\(money(safe)) a day once it starts", table: "Money"))
      case .current, .ended: details.append(String(localized: "\(money(safe)) a day to stay within", table: "Money"))
      }
    }
    if let pending = standing.pendingLimit {
      details.append(String(localized: "Limit \(money(pending.amountMinor)) from \(MoneyDates.text(pending.from, locale: locale))", table: "Money"))
    }
    self.details = details
  }

  /// A monthly budget's month that has ended: closed or still to close, spent against the limit it was measured against.
  init(_ standing: BudgetMonthStanding, locale: Locale) {
    let currency = standing.budget.currency
    let money = { (minor: Int64) in MoneyText.formatted(minor, currency, locale: locale) }
    let month = standing.month
    let spent = money(month.spentMinor)
    id = standing.id
    title = BudgetCopy.name(of: standing.budget)
    kind = [BudgetCopy.kind(standing.budget.record.period, locale: locale), currency.code].joined(separator: " · ")
    headline = BudgetCopy.headline(leftMinor: standing.leftMinor, spentMinor: month.spentMinor, currency: currency, locale: locale)
    if let limit = month.limitMinor {
      amount = String(localized: "\(spent) of \(money(limit))", table: "Money")
      self.limit = String(localized: "of \(money(limit))", table: "Money")
      progress = limit > 0 ? min(1, Double(month.spentMinor) / Double(limit)) : (month.spentMinor > 0 ? 1 : 0)
    } else {
      amount = String(localized: "\(spent) spent", table: "Money")
      limit = nil
      progress = nil
    }
    let over = standing.leftMinor.flatMap { $0 < 0 ? Int64(clamping: -Int128($0)) : nil }
    switch (standing.isClosed, standing.leftMinor, over) {
    case (_, nil, _):
      status = String(localized: "No limit set", table: "Money")
      badge = String(localized: "No limit", table: "Money")
      tone = .neutral
    case (true, _, let over?):
      status = String(localized: "Closed over by \(money(over))", table: "Money")
      badge = String(localized: "Over", table: "Money")
      tone = .warning
    case (true, _, nil):
      status = String(localized: "Closed within budget", table: "Money")
      badge = String(localized: "Within budget", table: "Money")
      tone = .success
    case (false, _, let over?):
      status = String(localized: "Finished over by \(money(over))", table: "Money")
      badge = String(localized: "Over", table: "Money")
      tone = .warning
    case (false, _, nil):
      status = String(localized: "Finished within budget", table: "Money")
      badge = String(localized: "Within budget", table: "Money")
      tone = .neutral
    }
    let reduction = standing.limit.flatMap { BudgetCopy.reduction($0, currency: currency, locale: locale) }
    details = [reduction, BudgetCopy.changedSinceClose(standing, locale: locale)].compactMap(\.self)
  }

  var accessibilityLabel: String {
    ([title, kind, amount, headline, status] + details).joined(separator: ", ")
  }
}

extension BudgetStandings {
  var running: [BudgetPeriodStanding] {
    budgets.filter { standing in
      if case .ended = standing.phase { return false }
      return true
    }
  }

  var ended: [BudgetPeriodStanding] {
    budgets.filter { standing in
      if case .ended = standing.phase { return true }
      return false
    }
    .sorted { $0.period.end > $1.period.end }
  }

  /// What the overview lists: every budget but a trip that ended before this month.
  var shownOnOverview: [BudgetPeriodStanding] {
    let monthStart = DateSpan.month(of: today)?.start ?? today
    return budgets.filter { standing in
      guard case .ended = standing.phase else { return true }
      return standing.period.end >= monthStart
    }
  }
}
