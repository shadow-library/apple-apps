import Foundation
import ShadowCore
import ShadowStore

/// What budget standings are computed from, read in one transaction: the live budgets with the expense each counts in, the periods already closed and
/// the account's zone.
public struct BudgetBook: Sendable, Equatable {
  public let settings: AccountSettingsRecord?
  public let assignments: BudgetAssignments
  /// Each closed period's close, which freezes the spending and limit it judged.
  public let closes: [PeriodCloseKey: PeriodClose]

  public var zone: AccountZone { AccountZone(settings: settings) }

  public init(settings: AccountSettingsRecord?, assignments: BudgetAssignments, closes: [PeriodCloseKey: PeriodClose] = [:]) {
    self.settings = settings
    self.assignments = assignments
    self.closes = closes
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
      let budgets = try Budgets.stored(in: transaction)
      let subscriptions = try SubscriptionRecord.listing(in: transaction).entries.map(\.record)
      let closes = try PeriodCloseRecord.listing(in: transaction).entries.map(\.record)
      return BudgetBook(
        settings: ledger.settings,
        assignments: BudgetAssignments(
          budgets: budgets, expenses: ledger.expenses, subscriptions: Dictionary(subscriptions.map { ($0.id, $0) }) { first, _ in first }),
        closes: Dictionary(closes.map { ($0.closeKey, $0.close) }) { first, _ in first })
    } catch {
      throw AccrueReadError(error)
    }
  }

  public var budgets: Budgets { assignments.budgets }

  /// What `period` of `budget` is measured against (`BudgetLimit`), reduced for the days on a trip when the budget says so; nil without a limit.
  public func limit(of budget: LiveBudget, for period: BudgetPeriod) -> BudgetLimit? {
    limit(of: budget, for: period, counting: expenses(of: budget.id, in: period))
  }

  /// `limit(of:for:)` with its subscription charges taken from `expenses`, the period's expenses as the reading counts them (those logged before a
  /// close's cutoff, for a close and its history).
  func limit(of budget: LiveBudget, for period: BudgetPeriod, counting expenses: [ExpenseRecord]) -> BudgetLimit? {
    guard let full = budget.limitMinor(for: period) else { return nil }
    let days = period.span.dayCount
    guard budget.record.period == .monthly, budget.record.reducesForTrips else { return BudgetLimit(fullMinor: full, tripDays: 0, days: days) }
    let away = assignments.budgets.tripDays(in: period.span)
    guard away > 0 else { return BudgetLimit(fullMinor: full, tripDays: away, days: days) }
    let charges = BudgetSpend.tally(expenses.filter { $0.cycle != nil })
    return BudgetLimit(fullMinor: full, fixedMinor: charges.spentMinor, tripDays: away, days: days)
  }

  /// The expenses a budget counts in `period`, oldest first.
  func expenses(of budget: UUID, in period: BudgetPeriod) -> [ExpenseRecord] {
    assignments.expenses(assignedTo: budget).filter { period.span.contains($0.occurredOn) }.sorted { first, second in
      first.occurredOn != second.occurredOn ? first.occurredOn < second.occurredOn : first.id.uuidString < second.id.uuidString
    }
  }

  /// The day a budget's months start to show from: the day it was created, or its earliest expense's when that came first, as an import can bring.
  func firstDay(of budget: LiveBudget) -> LocalDate {
    assignments.expenses(assignedTo: budget.id).map(\.occurredOn).min().map { min($0, budget.record.createdOn) } ?? budget.record.createdOn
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

  /// A period's spending as the expenses logged before its earliest close moment count it, and the median of their positive whole amounts: what its close
  /// freezes.
  func logged(_ budget: LiveBudget, in period: BudgetPeriod) -> LoggedPeriod {
    logged(budget, in: period, before: earliestCloseMillis(of: period))
  }

  /// A month's spending until a close freezes it: what its close would count. A month that can never close, from before the budget was created or with
  /// nothing logged in time, counts what was logged or imported into it at any time.
  func recorded(_ budget: LiveBudget, in month: BudgetPeriod) -> LoggedPeriod {
    guard month.start >= budget.record.createdOn else { return logged(budget, in: month, before: nil) }
    let inTime = logged(budget, in: month)
    return inTime.expenses.isEmpty ? logged(budget, in: month, before: nil) : inTime
  }

  private func logged(_ budget: LiveBudget, in period: BudgetPeriod, before cutoff: Int64?) -> LoggedPeriod {
    let expenses = expenses(of: budget.id, in: period).filter { expense in cutoff.map { expense.loggedAtMillis < $0 } ?? true }
    return LoggedPeriod(
      cutoffMillis: cutoff, expenses: expenses, spend: BudgetSpend.tally(expenses),
      medianExpenseMinor: BudgetHistory.median(expenses.map(\.amountMinor).filter { $0 > 0 }))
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
}
