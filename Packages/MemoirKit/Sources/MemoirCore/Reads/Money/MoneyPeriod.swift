import Foundation
import ShadowCore
import ShadowStore

/// One week, month or year of spending, the one holding today or an earlier one Money browses back to, with the budgets of that period.
public struct MoneyPeriod: Sendable, Hashable {
  public let home: CurrencyCode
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

  /// The period of `range` holding `anchor`, or today when there is none or it lies after today; nil until the vault has its settings.
  public static func make(_ book: MoneyBook, budgets: BudgetBook, range: FinanceRange, anchor: LocalDate?, today: LocalDate) throws(FinanceError) -> MoneyPeriod? {
    guard let home = book.home, let converter = book.converter else { return nil }
    guard let period = range.period(containing: min(anchor ?? today, today)) else { throw .dateOutOfRange }
    guard let periodBudgets = try PeriodBudgets.make(budgets, range: range, period: period, today: today) else { return nil }
    let earliest = book.expenses.map(\.occurredOn).min()
    let previous = earliest.flatMap { $0 < period.start ? range.period(-1, from: period.start) : nil }
    let next = period.end < today ? range.period(1, from: period.start) : nil
    return MoneyPeriod(
      home: home, today: today, spend: try RangeSpend.make(range, period: period, book: book, converter: converter, today: today), budgets: periodBudgets,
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

  static func make(_ book: BudgetBook, range: FinanceRange, period: DateSpan, today: LocalDate) throws(FinanceError) -> PeriodBudgets? {
    guard let converter = book.converter else { return nil }
    if range == .year && !period.contains(today) { return .pastYear }
    guard let month = DateSpan.month(of: min(period.end, today)) else { throw .dateOutOfRange }
    if month.contains(today) { return try BudgetStandings.make(book, today: today).map(PeriodBudgets.current) }
    return .month(BudgetMonth.make(book, month: BudgetPeriod(span: month), today: today, converter: converter))
  }
}

/// A month that has ended: each monthly budget's month, as its close froze it or as the expenses logged before its cutoff count it, and every trip
/// whose dates overlap the month, as it stands today.
public struct BudgetMonth: Sendable, Hashable {
  public let period: BudgetPeriod
  /// Home first, then by the day each was created; a budget other than Home only once it was created on or before the month's last day.
  public let monthly: [BudgetMonthStanding]
  /// By their first day.
  public let trips: [BudgetPeriodStanding]

  static func make(_ book: BudgetBook, month: BudgetPeriod, today: LocalDate, converter: BudgetConverter) -> BudgetMonth {
    var monthly = [BudgetMonthStanding]()
    var trips = [BudgetPeriodStanding]()
    for budget in book.liveBudgets(today: today) {
      switch budget.record.period {
      case .monthly:
        guard budget.isHome || budget.record.createdOn <= month.end else { continue }
        monthly.append(BudgetMonthStanding(budget: budget, month: month, today: today, book: book, converter: converter))
      case .trip(let from, let through):
        guard from <= month.end, through >= month.start, let span = DateSpan(start: from, end: through) else { continue }
        trips.append(BudgetPeriodStanding(budget: budget, period: BudgetPeriod(span: span), today: today, book: book, converter: converter))
      }
    }
    return BudgetMonth(period: month, monthly: monthly, trips: trips.sorted { $0.period.start < $1.period.start })
  }
}

/// Whether a month that has ended has closed: closed once replay holds its close or its deposit record arrived, not judged while a Hero pause overlaps
/// it (it never closes), else not closed yet or never scored.
public enum BudgetMonthState: Sendable, Hashable {
  case closed
  case notJudged
  case notClosed
}

/// One monthly budget's month that has ended, in the budget's currency.
public struct BudgetMonthStanding: Sendable, Hashable, Identifiable {
  public let budget: LiveBudget
  public let month: RecordedMonth
  public let state: BudgetMonthState
  /// The full limit and the days on a trip it was reduced for, as read today, only while that reading still gives `month.limitMinor`; nil without a
  /// limit, or once a later change of the limit or the reduction means a closed month's frozen limit no longer follows from it.
  public let limit: BudgetLimit?

  public var id: UUID { budget.id }

  /// The month's limit less its spending, below zero once over; nil without a limit.
  public var leftMinor: Int64? {
    month.limitMinor.map { Int64(clamping: Int128($0) - Int128(month.spentMinor)) }
  }

  /// The expenses left out of the spending for want of a rate; none once a close froze it.
  public var pending: PendingConversions {
    guard case .logged(_, let spend) = month.source else { return .none }
    return spend.pending
  }

  init(budget: LiveBudget, month period: BudgetPeriod, today: LocalDate, book: BudgetBook, converter: BudgetConverter) {
    let (recorded, logged) = RecordedMonth.read(budget, month: period, book: book, converter: converter)
    self.budget = budget
    month = recorded
    if recorded.isClosed {
      state = .closed
    } else {
      state = BudgetCloseReads.isPaused(period, in: book, today: today) ? .notJudged : .notClosed
    }
    if let logged {
      limit = logged
    } else {
      let current = book.limit(of: budget, for: period, counting: book.logged(budget, in: period, converter: converter).expenses)
      limit = current?.minor == recorded.limitMinor ? current : nil
    }
  }
}
