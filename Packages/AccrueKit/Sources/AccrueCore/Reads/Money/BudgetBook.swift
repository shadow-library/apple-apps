import Foundation
import ShadowCore
import ShadowStore

/// What budget standings are computed from, read in one transaction: the live budgets with the expense each counts in, the rates, the periods already
/// closed and the account's zone.
public struct BudgetBook: Sendable, Equatable {
  public let settings: AccountSettingsRecord?
  public let assignments: BudgetAssignments
  public let rates: [FxRateRecord]
  /// Each closed period's close, which freezes the spending and limit it judged.
  public let closes: [PeriodCloseKey: PeriodClose]
  /// Into the account's default currency; nil before the vault has settings.
  public let converter: BudgetConverter?

  public var zone: AccountZone { AccountZone(settings: settings) }

  public init(settings: AccountSettingsRecord?, assignments: BudgetAssignments, rates: [FxRateRecord], closes: [PeriodCloseKey: PeriodClose] = [:]) {
    self.settings = settings
    self.assignments = assignments
    self.rates = rates
    self.closes = closes
    converter = settings.map { BudgetConverter(home: $0.defaultCurrency, rates: rates) }
  }

  /// The converter is built from the settings and rates, so it is left out.
  public static func == (lhs: BudgetBook, rhs: BudgetBook) -> Bool {
    lhs.settings == rhs.settings && lhs.assignments == rhs.assignments && lhs.rates == rhs.rates && lhs.closes == rhs.closes
  }

  private static let memoKey = ReadMemoKey("com.shadow.library.accruecore.budget-book")

  public static func load(from transaction: ReadTransaction) throws(AccrueReadError) -> BudgetBook {
    try transaction.memoized(memoKey) { () throws(AccrueReadError) in try reading(transaction) }
  }

  private static func reading(_ transaction: ReadTransaction) throws(AccrueReadError) -> BudgetBook {
    let ledger: FinanceLedger
    do throws(FinanceError) {
      ledger = try FinanceLedger.load(from: transaction)
    } catch {
      throw .finance(error)
    }
    do throws(StoreError) {
      let budgets = Budgets(try BudgetRecord.listing(in: transaction), settings: ledger.settings)
      let subscriptions = try SubscriptionRecord.listing(in: transaction).entries.map(\.record)
      let closes = try PeriodCloseRecord.listing(in: transaction).entries.map(\.record)
      return BudgetBook(
        settings: ledger.settings,
        assignments: BudgetAssignments(
          budgets: budgets, expenses: ledger.expenses, subscriptions: Dictionary(subscriptions.map { ($0.id, $0) }) { first, _ in first }),
        rates: ledger.rates, closes: Dictionary(closes.map { ($0.closeKey, $0.close) }) { first, _ in first })
    } catch {
      throw AccrueReadError(error)
    }
  }

  /// The live budgets, with Home stood in for until `HomeBudget.ensure` writes it: monthly, in the account's default currency, its limit the account's
  /// monthly budget, created `today`, so it has no history yet.
  func liveBudgets(today: LocalDate) -> [LiveBudget] {
    let budgets = assignments.budgets
    guard budgets.home == nil, let settings else { return budgets.live }
    let home = BudgetRecord(id: HomeBudget.id, currency: settings.defaultCurrency, period: .monthly, createdOn: today)
    return [LiveBudget(record: home, settings: settings)] + budgets.live
  }

  /// What `period` of `budget` is measured against (`BudgetLimit`), reduced for the days on a trip when the budget says so; nil without a limit.
  /// `budget` need not be listed, as Home stood in for before it is written.
  public func limit(of budget: LiveBudget, for period: BudgetPeriod) -> BudgetLimit? {
    limit(of: budget, for: period, counting: expenses(of: budget.id, in: period))
  }

  /// `limit(of:for:)` with its subscription charges taken from `expenses`, the period's expenses as the reading counts them (those logged before a
  /// close's cutoff, for a close and its history). A charge still waiting for a rate, or one that cannot convert, keeps nothing whole.
  func limit(of budget: LiveBudget, for period: BudgetPeriod, counting expenses: [ExpenseRecord]) -> BudgetLimit? {
    guard let full = budget.limitMinor(for: period) else { return nil }
    let days = period.span.dayCount
    guard budget.record.period == .monthly, budget.record.reducesForTrips else { return BudgetLimit(fullMinor: full, tripDays: 0, days: days) }
    let away = assignments.budgets.tripDays(in: period.span)
    guard away > 0, let converter else { return BudgetLimit(fullMinor: full, tripDays: away, days: days) }
    let charges = BudgetSpend.tally(expenses.filter { $0.cycle != nil }) { converter.amount(of: $0, in: budget.currency) }
    return BudgetLimit(fullMinor: full, fixedMinor: charges.spentMinor, tripDays: away, days: days)
  }

  /// The expenses a budget counts in `period`, oldest first, so the one an overflow leaves out is the same on every device.
  func expenses(of budget: UUID, in period: BudgetPeriod) -> [ExpenseRecord] {
    assignments.expenses(assignedTo: budget).filter { period.span.contains($0.occurredOn) }.sorted { first, second in
      first.occurredOn != second.occurredOn ? first.occurredOn < second.occurredOn : first.id.uuidString < second.id.uuidString
    }
  }

  /// The first moment a period can close: the start of the day after its last grace day in the account's zone, so a zone change after the period moves it by
  /// at most the difference of the offsets; UTC without a known zone, so every device reads the same moment. Nil when the date falls outside the calendar.
  /// An ended period counts only the expenses logged before it.
  func earliestCloseMillis(of period: BudgetPeriod) -> Int64? {
    earliestCloseDay(of: period).flatMap(startMillis(of:))
  }

  /// The day after a period's last grace day, which its earliest close moment starts.
  func earliestCloseDay(of period: BudgetPeriod) -> LocalDate? {
    period.end.adding(days: BudgetThresholds.closeGraceDays + 1)
  }

  /// The start of `day` in the account's zone, as `earliestCloseMillis` reads it.
  func startMillis(of day: LocalDate) -> Int64? {
    try? zone.clock(device: .gmt).startOfDay(day)
  }

  /// A period's spending as the expenses logged before its cutoff count it, and the median of their positive whole amounts in the budget's currency:
  /// what a month's history reads until its close freezes it, and what the close freezes.
  func logged(_ budget: LiveBudget, in period: BudgetPeriod, converter: BudgetConverter) -> LoggedPeriod {
    let cutoff = earliestCloseMillis(of: period)
    let expenses = expenses(of: budget.id, in: period).filter { expense in cutoff.map { expense.loggedAtMillis < $0 } ?? true }
    return LoggedPeriod(
      cutoffMillis: cutoff, expenses: expenses, spend: BudgetSpend.tally(expenses) { converter.amount(of: $0, in: budget.currency) },
      medianExpenseMinor: BudgetHistory.median(expenses.compactMap { expense in converter.amount(of: expense, in: budget.currency).minor.flatMap { $0 > 0 ? $0 : nil } }))
  }
}

struct LoggedPeriod: Sendable {
  let cutoffMillis: Int64?
  let expenses: [ExpenseRecord]
  let spend: BudgetSpend
  let medianExpenseMinor: Int64?
}

/// The read-side thresholds of budgets, from the approved plan.
public enum BudgetThresholds {
  /// A budget is at risk once spending reaches this share of its limit, in thousandths.
  public static let atRiskThousandths: Int64 = 800
  /// The complete months a typical month is the median of.
  public static let typicalMonths = 3
  /// A budget calibrates until it has this many complete months.
  public static let calibrationMonths = 2
  /// A one-off is at least this many times the typical single expense.
  public static let oneOffMultiple: Int64 = 10
  /// While no typical single expense is known, a one-off is at least this share of the limit, in thousandths.
  public static let oneOffLimitThousandths: Int64 = 100
  /// Days after a period ends before it closes, for expenses logged late.
  public static let closeGraceDays = 3
  /// Days a close may wait beyond the grace for exchange rates.
  public static let pendingHoldDays = 7
}
