import Foundation

/// Where a trend month's figures come from: the month holding today as it stands, or an ended month as `BudgetMonthStanding` reads it.
public enum BudgetTrendState: Sendable, Hashable {
  case current
  case ended(BudgetMonthState)
}

/// One month of a monthly budget, in the budget's currency, without the part drawn on savings.
public struct BudgetTrendMonth: Sendable, Hashable, Identifiable {
  public let period: BudgetPeriod
  public let state: BudgetTrendState
  public let spentMinor: Int64
  /// What the month is measured against, reduced for the days on a trip when the budget says so; a closed month's is the one its close froze. Nil
  /// without a limit.
  public let limitMinor: Int64?
  /// The full limit and the days on a trip it was reduced for, while that reading gives `limitMinor`; nil without a limit, or once a closed month's
  /// frozen limit no longer follows from it.
  public let limit: BudgetLimit?
  /// The expenses left out of `spentMinor` for want of a rate; none once a close froze it.
  public let pending: PendingConversions

  public var id: LocalDate { period.start }
}

/// The last `BudgetTrend.monthCount` months of one monthly budget, oldest first and ending with the month holding today, and the trips of those months.
/// A budget other than Home starts at the month it was created in.
public struct BudgetTrend: Sendable, Hashable {
  public static let monthCount = 12

  public let today: LocalDate
  public let budget: LiveBudget
  /// Every live monthly budget, Home first, which the trend can show.
  public let monthlyBudgets: [LiveBudget]
  public let months: [BudgetTrendMonth]
  /// The live trips that have started and share a day with the months, as they stand today, newest first.
  public let trips: [BudgetPeriodStanding]

  /// `budget` when it is a live monthly budget, else Home; nil until the vault has its settings.
  public static func make(_ book: BudgetBook, budget id: UUID?, today: LocalDate) throws(FinanceError) -> BudgetTrend? {
    guard let converter = book.converter else { return nil }
    let live = book.liveBudgets(today: today)
    let monthly = live.filter { $0.record.period == .monthly }
    guard let budget = monthly.first(where: { $0.id == id }) ?? monthly.first(where: \.isHome) else { return nil }
    guard let current = DateSpan.month(of: today), let first = current.start.adding(months: 1 - monthCount) else { throw .dateOutOfRange }
    var months = [BudgetTrendMonth]()
    var start: LocalDate? = first
    while let monthStart = start, monthStart <= current.start {
      guard let span = DateSpan.month(of: monthStart) else { throw .dateOutOfRange }
      let period = BudgetPeriod(span: span)
      start = monthStart.adding(months: 1)
      guard budget.isHome || budget.record.createdOn <= span.end else { continue }
      months.append(month(budget, period: period, today: today, book: book, converter: converter))
    }
    let trips = live.compactMap { trip -> BudgetPeriodStanding? in
      guard case .trip(let from, let through) = trip.record.period, from <= today, through >= first, let span = DateSpan(start: from, end: through) else { return nil }
      return BudgetPeriodStanding(budget: trip, period: BudgetPeriod(span: span), today: today, book: book, converter: converter)
    }
    return BudgetTrend(
      today: today, budget: budget, monthlyBudgets: monthly, months: months,
      trips: trips.sorted { $0.period.start != $1.period.start ? $0.period.start > $1.period.start : Budgets.precedes($0.budget, $1.budget) })
  }

  private static func month(_ budget: LiveBudget, period: BudgetPeriod, today: LocalDate, book: BudgetBook, converter: BudgetConverter) -> BudgetTrendMonth {
    guard today > period.end else {
      let standing = BudgetPeriodStanding(budget: budget, period: period, today: today, book: book, converter: converter)
      return BudgetTrendMonth(
        period: period, state: .current, spentMinor: standing.spend.spentMinor, limitMinor: standing.limitMinor, limit: standing.limit,
        pending: standing.spend.pending)
    }
    let standing = BudgetMonthStanding(budget: budget, month: period, today: today, book: book, converter: converter)
    return BudgetTrendMonth(
      period: period, state: .ended(standing.state), spentMinor: standing.month.spentMinor, limitMinor: standing.month.limitMinor, limit: standing.limit,
      pending: standing.pending)
  }
}
