import Foundation
import ShadowCore
import ShadowStore

/// One week, month or year of spending, the one holding today or an earlier one Money browses back to, with the budgets of that period.
public struct MoneyPeriod: Sendable, Hashable {
  public let today: LocalDate
  public let spend: RangeSpend
  public let budgets: PeriodBudgets
  /// What to browse to next, nil at either end: back stops at the period holding the earliest live expense, forward at the one holding today. Each is
  /// that period's last day, or today for the period holding it.
  public let previousAnchor: LocalDate?
  public let nextAnchor: LocalDate?

  public var range: FinanceRange { spend.range }
  public var period: DateSpan { spend.period }
  public var isCurrent: Bool { spend.isCurrent }

  /// The period of `range` holding `anchor`, or today when there is none or it lies after today.
  public static func make(_ book: MoneyBook, budgets: BudgetBook, range: FinanceRange, anchor: LocalDate?, today: LocalDate) throws(FinanceError) -> MoneyPeriod {
    guard let period = range.period(containing: min(anchor ?? today, today)) else { throw .dateOutOfRange }
    let earliest = book.expenses.map(\.occurredOn).min()
    let previous = earliest.flatMap { $0 < period.start ? range.period(-1, from: period.start) : nil }
    let next = period.end < today ? range.period(1, from: period.start) : nil
    return MoneyPeriod(
      today: today, spend: try RangeSpend.make(range, period: period, book: book, budgets: budgets.budgets, today: today),
      budgets: try PeriodBudgets.make(budgets, range: range, period: period, today: today),
      previousAnchor: previous.map { min($0.end, today) }, nextAnchor: next.map { min($0.end, today) })
  }
}

/// The budgets a browsed period shows. A week shows the month holding its last day, or today when that comes first.
public enum PeriodBudgets: Sendable, Hashable {
  /// The period's month or year holds today: every budget as it stands.
  case current(BudgetStandings)
  /// A month that has ended.
  case month(BudgetMonth)
  /// A year that has ended; budgets are kept by month.
  case pastYear

  static func make(_ book: BudgetBook, range: FinanceRange, period: DateSpan, today: LocalDate) throws(FinanceError) -> PeriodBudgets {
    if range == .year && !period.contains(today) { return .pastYear }
    guard let month = DateSpan.month(of: min(period.end, today)) else { throw .dateOutOfRange }
    if month.contains(today) { return .current(try BudgetStandings.make(book, today: today)) }
    return .month(BudgetMonth.make(book, month: BudgetPeriod(span: month), today: today))
  }
}

/// A month that has ended: each monthly budget's month, as its close froze it or as the expenses logged before its cutoff count it, and every trip
/// whose dates overlap the month, as it stands today.
public struct BudgetMonth: Sendable, Hashable {
  public let period: BudgetPeriod
  /// By the day each was created, from its first day on (`BudgetBook.firstDay(of:)`).
  public let monthly: [BudgetMonthStanding]
  /// By their first day.
  public let trips: [BudgetPeriodStanding]

  static func make(_ book: BudgetBook, month: BudgetPeriod, today: LocalDate) -> BudgetMonth {
    var monthly = [BudgetMonthStanding]()
    var trips = [BudgetPeriodStanding]()
    for budget in book.budgets.live {
      switch budget.record.period {
      case .monthly:
        guard book.firstDay(of: budget) <= month.end else { continue }
        monthly.append(BudgetMonthStanding(budget: budget, month: month, book: book))
      case .trip(let from, let through):
        guard from <= month.end, through >= month.start, let span = DateSpan(start: from, end: through) else { continue }
        trips.append(BudgetPeriodStanding(budget: budget, period: BudgetPeriod(span: span), today: today, book: book))
      }
    }
    return BudgetMonth(period: month, monthly: monthly, trips: trips.sorted { $0.period.start < $1.period.start })
  }
}

/// One monthly budget's month that has ended, in the budget's currency.
public struct BudgetMonthStanding: Sendable, Hashable, Identifiable {
  public let budget: LiveBudget
  public let month: RecordedMonth
  /// The full limit and the days on a trip it was reduced for, as read now, only while that reading still gives `month.limitMinor`; nil without a
  /// limit, or once a later change of the limit or the reduction means a closed month's frozen limit no longer follows from it.
  public let limit: BudgetLimit?
  /// What the month's expenses come to now less what its close counted: logged or raised since then, or below zero when some were deleted or refunded.
  public let changedSinceCloseMinor: Int64

  public var id: UUID { budget.id }
  public var isClosed: Bool { month.isClosed }

  /// The month's limit less its spending, below zero once over; nil without a limit.
  public var leftMinor: Int64? {
    month.limitMinor.map { Int64(clamping: Int128($0) - Int128(month.spentMinor)) }
  }

  init(budget: LiveBudget, month period: BudgetPeriod, book: BudgetBook) {
    let (recorded, logged) = RecordedMonth.read(budget, month: period, book: book)
    self.budget = budget
    month = recorded
    let current = BudgetSpend.tally(book.expenses(of: budget.id, in: period)).spentMinor
    changedSinceCloseMinor = recorded.isClosed ? Int64(clamping: Int128(current) - Int128(recorded.spentMinor)) : 0
    if let logged {
      limit = logged
    } else {
      let current = book.limit(of: budget, for: period, counting: book.recorded(budget, in: period).expenses)
      limit = current?.minor == recorded.limitMinor ? current : nil
    }
  }
}
