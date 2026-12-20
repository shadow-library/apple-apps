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

  /// What a limit reduced for the days on a trip was reduced from, and for how many days; nil while nothing reduces it.
  static func reduction(_ limit: BudgetLimit, currency: CurrencyCode, locale: Locale) -> String? {
    guard limit.isReduced else { return nil }
    return String(localized: "Reduced from \(MoneyText.formatted(limit.fullMinor, currency, locale: locale)) for \(limit.tripDays) days on a trip", table: "Money")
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
  let amount: String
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
    if let limit = standing.limitMinor {
      amount = String(localized: "\(spent) of \(money(limit))", table: "Money")
      progress = limit > 0 ? min(1, Double(standing.spend.spentMinor) / Double(limit)) : (standing.spend.spentMinor > 0 ? 1 : 0)
    } else {
      amount = String(localized: "\(spent) spent", table: "Money")
      progress = nil
    }
    switch (standing.phase, standing.pace) {
    case (_, .noLimit):
      status = String(localized: "No limit set", table: "Money")
      tone = .neutral
    case (.ended, .over(let by)):
      status = String(localized: "Finished over by \(money(by))", table: "Money")
      tone = .warning
    case (.ended, _):
      status = String(localized: "Finished within budget", table: "Money")
      tone = .neutral
    case (_, .onTrack):
      status = String(localized: "On track", table: "Money")
      tone = .success
    case (_, .atRisk(.mostlySpent)):
      status = String(localized: "At risk: mostly spent", table: "Money")
      tone = .warning
    case (_, .atRisk(.projectedOver)):
      status = String(localized: "At risk: on pace to go over", table: "Money")
      tone = .warning
    case (_, .over(let by)):
      status = String(localized: "Over by \(money(by))", table: "Money")
      tone = .danger
    }
    var details = [BudgetCopy.phase(standing, locale: locale)]
    if case .trip = standing.budget.record.period, case .current = standing.phase, let average = standing.dailyAverageMinor {
      details.append(String(localized: "\(money(average)) a day so far", table: "Money"))
    }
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
    if let limit = month.limitMinor {
      amount = String(localized: "\(spent) of \(money(limit))", table: "Money")
      progress = limit > 0 ? min(1, Double(month.spentMinor) / Double(limit)) : (month.spentMinor > 0 ? 1 : 0)
    } else {
      amount = String(localized: "\(spent) spent", table: "Money")
      progress = nil
    }
    let over = standing.leftMinor.flatMap { $0 < 0 ? Int64(clamping: -Int128($0)) : nil }
    switch (standing.isClosed, standing.leftMinor, over) {
    case (_, nil, _):
      status = String(localized: "No limit set", table: "Money")
      tone = .neutral
    case (true, _, let over?):
      status = String(localized: "Closed over by \(money(over))", table: "Money")
      tone = .warning
    case (true, _, nil):
      status = String(localized: "Closed within budget", table: "Money")
      tone = .success
    case (false, _, let over?):
      status = String(localized: "Finished over by \(money(over))", table: "Money")
      tone = .warning
    case (false, _, nil):
      status = String(localized: "Finished within budget", table: "Money")
      tone = .neutral
    }
    details = standing.limit.flatMap { BudgetCopy.reduction($0, currency: currency, locale: locale) }.map { [$0] } ?? []
  }

  var accessibilityLabel: String {
    ([title, kind, amount, status] + details).joined(separator: ", ")
  }
}

/// The Money screen's budget figure: how many budgets under way are on track, and how many are at risk or over.
struct BudgetSummary: Equatable, Sendable {
  let value: String
  let caption: String

  init(_ standings: BudgetStandings) {
    let measured = standings.budgets.filter { standing in
      guard case .current = standing.phase else { return false }
      return standing.pace != .noLimit
    }
    guard !measured.isEmpty else {
      value = String(localized: "No limits set", table: "Money")
      caption = String(localized: "Give a budget a limit in Budgets.", table: "Money")
      return
    }
    let onTrack = measured.count { $0.pace == .onTrack }
    let atRisk = measured.count { if case .atRisk = $0.pace { true } else { false } }
    let over = measured.count { if case .over = $0.pace { true } else { false } }
    value = String(localized: "\(onTrack) of \(measured.count) on track", table: "Money")
    var parts = [String]()
    if atRisk > 0 { parts.append(String(localized: "\(atRisk) at risk", table: "Money")) }
    if over > 0 { parts.append(String(localized: "\(over) over", table: "Money")) }
    caption = parts.isEmpty ? String(localized: "None at risk", table: "Money") : parts.joined(separator: " · ")
  }
}

extension BudgetSummary {
  /// The period's budgets: those under way while its month holds today, a past month's and its ended trips by how they finished, and none for a past
  /// year.
  init?(_ budgets: PeriodBudgets) {
    switch budgets {
    case .current(let standings): self.init(standings)
    case .month(let month): self.init(month)
    case .pastYear: return nil
    }
  }

  init(_ month: BudgetMonth) {
    let monthly = month.monthly.compactMap(\.leftMinor)
    let trips = month.trips.filter { if case .ended = $0.phase { true } else { false } }.compactMap(\.leftMinor)
    let finished = monthly + trips
    guard !finished.isEmpty else {
      value = String(localized: "No limits set", table: "Money")
      caption = String(localized: "No budget had a limit that month.", table: "Money")
      return
    }
    let over = finished.count { $0 < 0 }
    value = String(localized: "\(finished.count - over) of \(finished.count) within", table: "Money")
    caption = over > 0 ? String(localized: "\(over) over", table: "Money") : String(localized: "None over", table: "Money")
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

  /// What the Money screen's rail lists: every budget but a trip that ended before this month.
  var shownOnRail: [BudgetPeriodStanding] {
    let monthStart = DateSpan.month(of: today)?.start ?? today
    return budgets.filter { standing in
      guard case .ended = standing.phase else { return true }
      return standing.period.end >= monthStart
    }
  }
}
