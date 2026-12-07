import Foundation

/// A limit for a new trip learned from the last one in its currency: that trip's spending per day, halves up, times the new trip's days.
public struct TripLimitSuggestion: Sendable, Hashable {
  /// The most recent ended trip in the currency that counted an expense.
  public let trip: LiveBudget
  public let currency: CurrencyCode
  public let dailyMinor: Int64
  public let days: Int
  public let limitMinor: Int64
}

/// What planning a trip starts from: whether to offer it, the days and currency a new trip starts with, and the limit the last trip suggests.
public enum TripPlanning {
  /// A trip starting within this many days, or one under way, is already planned.
  public static let horizonDays = 30
  public static let defaultDays = 7

  /// No trip is under way and none starts within `horizonDays`.
  public static func offers(_ standings: BudgetStandings) -> Bool {
    !standings.budgets.contains { standing in
      guard case .trip = standing.budget.record.period else { return false }
      switch standing.phase {
      case .current: return true
      case .upcoming(let days): return days <= horizonDays
      case .ended: return false
      }
    }
  }

  /// `defaultDays` from tomorrow.
  public static func defaultDates(today: LocalDate) -> DateSpan? {
    guard let first = today.adding(days: 1), let last = first.adding(days: defaultDays - 1) else { return nil }
    return DateSpan(start: first, end: last)
  }

  /// The first offered currency other than the one most used in the 30 days up to `today` (home when nothing was), so a trip starts away from home;
  /// home when every offered currency is that one.
  public static func currency(_ defaults: ExpenseDefaults, today: LocalDate, offered: [CurrencyCode]) -> CurrencyCode {
    let usual = defaults.mostUsed(through: today) ?? defaults.home
    return offered.first { $0 != usual } ?? defaults.home
  }

  /// Nil without an ended trip in `currency` that counted an expense, for dates that do not read, or for a limit past what a budget may hold.
  public static func suggestion(_ standings: BudgetStandings, currency: CurrencyCode, from: LocalDate, through: LocalDate) -> TripLimitSuggestion? {
    guard let span = DateSpan(start: from, end: through) else { return nil }
    let last = standings.budgets.filter { standing in
      guard case .trip = standing.budget.record.period, standing.phase == .ended, standing.budget.currency == currency else { return false }
      return standing.spend.counted > 0
    }
    .max { first, second in
      first.period.end != second.period.end ? first.period.end < second.period.end : Budgets.precedes(second.budget, first.budget)
    }
    guard let last, let daily = last.dailyAverageMinor else { return nil }
    let limit = Int64(clamping: Int128(daily) * Int128(span.dayCount))
    do throws(FinanceError) {
      try AmountLimits.check(limit, currency: currency, requiresPositive: true)
    } catch {
      return nil
    }
    return TripLimitSuggestion(trip: last.budget, currency: currency, dailyMinor: daily, days: span.dayCount, limitMinor: limit)
  }
}
