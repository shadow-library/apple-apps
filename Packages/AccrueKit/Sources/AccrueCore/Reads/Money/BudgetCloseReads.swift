import Foundation
import ShadowCore
import ShadowStore

public enum BudgetCloseOutcome: String, Sendable, Hashable {
  case within
  case over
}

/// Why a close puts nothing into savings.
public enum CloseDepositSkip: String, Sendable, Hashable {
  case trip
  /// The budget has fewer complete months than `BudgetThresholds.calibrationMonths` before the period.
  case calibrating
  case over
  /// Spending reached the deposit reference (`BudgetPeriodStanding.depositReferenceMinor`), or what was left of it rounds to nothing in home.
  case reachedReference = "reached_reference"
  /// The budget's currency had no recorded rate on or before the close day once the pending hold ended.
  case rateMissing = "rate_missing"
  case unconvertible
}

/// What a close puts into savings, in the home currency.
public enum CloseDeposit: Sendable, Hashable {
  /// Above zero; `rate` is the price of one unit of the budget's currency in home that converted it, nil for a budget in the home currency.
  case amount(Int64, rate: DecimalText?)
  case skipped(CloseDepositSkip)

  public var amountMinor: Int64 {
    guard case .amount(let minor, _) = self else { return 0 }
    return minor
  }

  var rate: DecimalText? {
    guard case .amount(_, let rate) = self else { return nil }
    return rate
  }
}

/// A budget period that has ended and may be closed now, with what its close judges: the outcome, the spending and limit it freezes and the deposit.
public struct ClosablePeriod: Sendable, Hashable, Identifiable {
  public let budget: LiveBudget
  public let period: BudgetPeriod
  public let outcome: BudgetCloseOutcome
  /// In the budget's currency: the expenses logged before the earliest close moment (`BudgetBook.logged`).
  public let spentMinor: Int64
  /// `BudgetLimit.minor`, reduced for the days on a trip when the budget says so.
  public let limitMinor: Int64
  public let medianExpenseMinor: Int64?
  /// Expenses left out of `spentMinor` because they still wait for a rate after the hold, or cannot convert.
  public let excluded: PendingConversions
  public let deposit: CloseDeposit
  public let home: CurrencyCode
  /// The account's day and instant the period was judged at; the close writes what the vault reads at this moment.
  public let judged: EditMoment

  public var key: PeriodCloseKey { PeriodCloseKey(budget: budget.id, periodStart: period.start) }
  public var id: PeriodCloseKey { key }

  var close: PeriodClose {
    PeriodClose(
      depositedMinor: deposit.amountMinor, currency: home, rate: deposit.rate, closedOn: judged.today, spentMinor: spentMinor, limitMinor: limitMinor,
      medianExpenseMinor: medianExpenseMinor)
  }
}

/// What the vault's closes hold for a budget edit, which `BudgetEdits.preview` cannot read for itself: each budget's ended periods still to be judged,
/// whose limit an edit must leave as it was; the days a live trip covers in each of those that is a month (by its first day, only where a trip does),
/// which turning a budget's reduction for trips on or off would change; the month starts some monthly budget has closed, which a trip's end must not
/// move across; and the month starts a monthly budget that reduces for trips has closed or still waits to close, whose trip days no trip edit may move.
public struct BudgetCloseState: Sendable, Hashable {
  public let awaiting: [UUID: [BudgetPeriod]]
  public let awaitingTripDays: [LocalDate: Int]
  public let closed: Set<PeriodCloseKey>
  public let closedMonths: Set<LocalDate>
  public let closedReducedMonths: Set<LocalDate>
  public let awaitingReducedMonths: Set<LocalDate>

  public static let none = BudgetCloseState(awaiting: [:], closed: [], closedMonths: [])

  public init(
    awaiting: [UUID: [BudgetPeriod]], awaitingTripDays: [LocalDate: Int] = [:], closed: Set<PeriodCloseKey>, closedMonths: Set<LocalDate>,
    closedReducedMonths: Set<LocalDate> = [], awaitingReducedMonths: Set<LocalDate> = []
  ) {
    self.awaiting = awaiting
    self.awaitingTripDays = awaitingTripDays
    self.closed = closed
    self.closedMonths = closedMonths
    self.closedReducedMonths = closedReducedMonths
    self.awaitingReducedMonths = awaitingReducedMonths
  }
}

/// Which budget periods can close, and how each would close.
///
/// A period closes once it has ended and its earliest close moment (`BudgetBook.earliestCloseMillis`, the moment its history stops counting newly logged
/// expenses) has passed. While an expense of the period waits for a rate, or a foreign budget's deposit has no rate to convert at, it waits until
/// `BudgetThresholds.pendingHoldDays` days after that moment, then closes without them: the expenses are left out and the deposit is zero. An expense that
/// cannot convert never holds a close.
///
/// Only live budgets with a limit close, and only a period with at least one expense counted: a month nothing was logged in, Home's included, would
/// otherwise put a whole month's budget into savings that nobody saved. A monthly budget closes the months starting on or after the day it was created; a
/// trip closes once, when it starts at most `BudgetEdits.tripBackdatingDays` before that day.
public enum BudgetCloseReads {
  /// The periods that can close at `moment`, oldest first, then in the budgets' order.
  public static func closable(in transaction: ReadTransaction, at moment: EditMoment) throws(AccrueReadError) -> [ClosablePeriod] {
    closable(try BudgetBook.load(from: transaction), at: moment)
  }

  static func closable(_ book: BudgetBook, at moment: EditMoment) -> [ClosablePeriod] {
    guard let converter = book.converter else { return [] }
    var found = [(order: Int, period: ClosablePeriod)]()
    for (order, budget) in book.liveBudgets(today: moment.today).enumerated() {
      for period in candidates(of: budget, today: moment.today) {
        guard let closable = evaluate(budget, period: period, book: book, converter: converter, at: moment) else { continue }
        found.append((order, closable))
      }
    }
    return found.sorted { first, second in
      first.period.period.start != second.period.period.start ? first.period.period.start < second.period.period.start : first.order < second.order
    }.map(\.period)
  }

  /// `awaiting` holds, for each budget, the ended periods that are not closed and will close once their time comes.
  public static func state(_ book: BudgetBook, today: LocalDate) -> BudgetCloseState {
    let closed = Set(book.closes.keys)
    let budgets = book.liveBudgets(today: today)
    let monthly = Set(budgets.filter { $0.record.period == .monthly }.map(\.id))
    let someday = EditMoment(instantMillis: .max, today: today)
    var awaiting = [UUID: [BudgetPeriod]]()
    if let converter = book.converter {
      for budget in budgets {
        let periods = candidates(of: budget, today: today).filter { evaluate(budget, period: $0, book: book, converter: converter, at: someday) != nil }
        if !periods.isEmpty { awaiting[budget.id] = periods }
      }
    }
    var tripDays = [LocalDate: Int]()
    for (budget, periods) in awaiting where monthly.contains(budget) {
      for period in periods {
        let days = book.assignments.budgets.tripDays(in: period.span)
        if days > 0 { tripDays[period.start] = days }
      }
    }
    let reducing = Set(budgets.filter { $0.record.period == .monthly && $0.record.reducesForTrips }.map(\.id))
    return BudgetCloseState(
      awaiting: awaiting, awaitingTripDays: tripDays, closed: closed, closedMonths: Set(closed.filter { monthly.contains($0.budget) }.map(\.periodStart)),
      closedReducedMonths: Set(closed.filter { reducing.contains($0.budget) }.map(\.periodStart)),
      awaitingReducedMonths: Set(awaiting.filter { reducing.contains($0.key) }.values.joined().map(\.start)))
  }

  /// The ended periods of a budget that may close, oldest first.
  static func candidates(of budget: LiveBudget, today: LocalDate) -> [BudgetPeriod] {
    let createdOn = budget.record.createdOn
    switch budget.record.period {
    case .monthly:
      var periods = [BudgetPeriod]()
      var start = firstMonth(onOrAfter: createdOn)
      while let monthStart = start, let span = DateSpan.month(of: monthStart), span.end < today {
        periods.append(BudgetPeriod(span: span))
        start = monthStart.adding(months: 1)
      }
      return periods
    case .trip(let from, let through):
      guard let backdated = createdOn.adding(days: -BudgetEdits.tripBackdatingDays), from >= backdated, through < today, let span = DateSpan(start: from, end: through)
      else { return [] }
      return [BudgetPeriod(span: span)]
    }
  }

  /// How `period` would close at `moment`; nil once closed, before its earliest close moment, during a hold, without a limit or with no expense counted.
  static func evaluate(_ budget: LiveBudget, period: BudgetPeriod, book: BudgetBook, converter: BudgetConverter, at moment: EditMoment) -> ClosablePeriod? {
    let key = PeriodCloseKey(budget: budget.id, periodStart: period.start)
    guard book.closes[key] == nil, let earliest = book.earliestCloseMillis(of: period), moment.instantMillis >= earliest else { return nil }
    let logged = book.logged(budget, in: period, converter: converter)
    guard logged.spend.counted > 0, let limit = book.limit(of: budget, for: period, counting: logged.expenses)?.minor else { return nil }
    let spent = logged.spend.spentMinor
    let outcome: BudgetCloseOutcome = spent > limit ? .over : .within
    let history = BudgetHistory.make(budget: budget, before: period, today: moment.today, book: book, converter: converter)
    let deposit = deposit(budget, outcome: outcome, spentMinor: spent, limitMinor: limit, history: history, converter: converter, today: moment.today)
    if logged.spend.pending.awaitingRate > 0 || deposit == .skipped(.rateMissing) {
      guard let held = book.earliestCloseDay(of: period)?.adding(days: BudgetThresholds.pendingHoldDays).flatMap(book.startMillis(of:)), moment.instantMillis >= held
      else { return nil }
    }
    return ClosablePeriod(
      budget: budget, period: period, outcome: outcome, spentMinor: spent, limitMinor: limit, medianExpenseMinor: logged.medianExpenseMinor,
      excluded: logged.spend.pending, deposit: deposit, home: converter.home, judged: moment)
  }

  /// A monthly budget within its limit and past calibration deposits its reference less what it spent, converted into home at its currency's newest
  /// recorded rate on or before the close day, halves up.
  private static func deposit(
    _ budget: LiveBudget, outcome: BudgetCloseOutcome, spentMinor: Int64, limitMinor: Int64, history: BudgetHistory?, converter: BudgetConverter, today: LocalDate
  ) -> CloseDeposit {
    guard budget.record.period == .monthly else { return .skipped(.trip) }
    guard outcome == .within else { return .skipped(.over) }
    guard let reference = BudgetPeriodStanding.depositReference(limitMinor: limitMinor, history: history) else { return .skipped(.calibrating) }
    let left = Int64(clamping: Int128(reference) - Int128(spentMinor))
    guard left > 0 else { return .skipped(.reachedReference) }
    let rate = budget.currency == converter.home ? nil : converter.latestRate(of: budget.currency, onOrBefore: today)?.rate
    switch HomeConverter.convert(MoneyAmount(amountMinor: left, currency: budget.currency), home: converter.home, rate: rate) {
    case .converted(let minor): return minor > 0 ? .amount(minor, rate: rate) : .skipped(.reachedReference)
    case .awaitingRate: return .skipped(.rateMissing)
    case .unconvertible: return .skipped(.unconvertible)
    }
  }

  private static func firstMonth(onOrAfter date: LocalDate) -> LocalDate? {
    guard let start = LocalDate(year: date.year, month: date.month, day: 1) else { return nil }
    return start == date ? start : start.adding(months: 1)
  }
}
