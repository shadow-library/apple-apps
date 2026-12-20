import Foundation
import ShadowCore
import ShadowStore

/// What savings and goals are computed from, read in one transaction: the budget book (expenses, closes), every
/// readable budget record with the deleted ones, whose deposits still count, the goals not deleted, and which categories are essential.
public struct SavingsBook: Sendable, Equatable {
  public let budgets: BudgetBook
  public let budgetRecords: [BudgetRecord]
  public let goals: [SavingsGoalRecord]
  public let unreadableGoals: Int
  public let essentials: CategoryEssentials

  public init(budgets: BudgetBook, budgetRecords: [BudgetRecord], goals: [SavingsGoalRecord], unreadableGoals: Int = 0, essentials: CategoryEssentials) {
    self.budgets = budgets
    self.budgetRecords = budgetRecords
    self.goals = goals
    self.unreadableGoals = unreadableGoals
    self.essentials = essentials
  }

  private static let memoKey = ReadMemoKey("com.shadow.library.accruecore.savings-book")

  public static func load(from transaction: ReadTransaction) throws(AccrueReadError) -> SavingsBook {
    try transaction.memoized(memoKey) { () throws(AccrueReadError) in try reading(transaction) }
  }

  private static func reading(_ transaction: ReadTransaction) throws(AccrueReadError) -> SavingsBook {
    let budgets = try BudgetBook.load(from: transaction)
    do throws(StoreError) {
      let records = try BudgetRecord.listing(in: transaction)
      let goals = try SavingsGoalRecord.listing(in: transaction)
      let categories = try ExpenseCategoryRecord.listing(in: transaction)
      return SavingsBook(
        budgets: budgets, budgetRecords: records.entries.map(\.record), goals: goals.entries.filter { !$0.isRemoved }.map(\.record), unreadableGoals: goals.unreadable,
        essentials: CategoryEssentials(records: categories.entries.map(\.record)))
    } catch {
      throw AccrueReadError(error)
    }
  }

  /// The currencies savings are kept in: the monthly budgets', then those a close, a withdrawal or a goal still holds after its budget was deleted.
  public var currencies: [CurrencyCode] {
    let deposited = budgets.closes.values.filter { $0.depositedMinor > 0 }.map(\.currency)
    let withdrawn = budgets.assignments.expenses.filter { $0.savingsPortionMinor > 0 }.map(\.currency)
    return budgets.budgets.ordered(budgets.budgets.currencies + deposited + withdrawn + goals.map(\.currency))
  }

  /// Every live expense in `currency` that drew on savings.
  func withdrawals(in currency: CurrencyCode) -> [SavingsWithdrawal] {
    budgets.assignments.expenses.filter { $0.currency == currency && $0.savingsPortionMinor > 0 }.map { expense in
      SavingsWithdrawal(expense: expense.id, occurredOn: expense.occurredOn, goal: expense.goal, minor: expense.savingsPortionMinor)
    }
  }
}

extension SavingsGoalRecord {
  /// Fill order: by rank, two goals given the same rank on two devices by id.
  static func precedes(_ first: SavingsGoalRecord, _ second: SavingsGoalRecord) -> Bool {
    first.rank != second.rank ? first.rank < second.rank : first.id.uuidString < second.id.uuidString
  }
}

/// The part of one expense paid from savings.
public struct SavingsWithdrawal: Sendable, Hashable {
  public let expense: UUID
  public let occurredOn: LocalDate
  public let goal: UUID?
  public let minor: Int64
}

public enum SavingsStanding: Sendable, Hashable {
  case saving
  /// Below zero: later deposits repay this before any goal fills.
  case repaying(owedMinor: Int64)
}

/// Savings in one currency: every deposit in it less every withdrawal in it. Two devices can each draw within what is available and leave the balance
/// below the floor once both arrive: it is shown as it is and nothing more can be drawn until deposits bring it back.
public struct SavingsBalance: Sendable, Hashable {
  public let currency: CurrencyCode
  public let depositedMinor: Int64
  public let withdrawnMinor: Int64
  public let balanceMinor: Int64
  /// How far below zero savings may go: this month's limit of the monthly budget in the currency; nil without one.
  public let borrowingMinor: Int64?
  /// The balance less the floor (`-borrowingMinor`), never below zero.
  public let availableMinor: Int64
  public let standing: SavingsStanding

  /// The balance less the floor, below zero once draws from two devices went past it.
  let headroom: Int128

  static func make(_ book: SavingsBook, currency: CurrencyCode, today: LocalDate, excluding expense: UUID? = nil) -> SavingsBalance {
    let deposited = book.budgets.closes.values.filter { $0.currency == currency }.reduce(Int128(0)) { $0 + Int128(max(0, $1.depositedMinor)) }
    let withdrawn = book.withdrawals(in: currency).filter { $0.expense != expense }.reduce(Int128(0)) { $0 + Int128($1.minor) }
    let borrowing = DateSpan.month(of: today).flatMap { book.budgets.budgets.monthly(in: currency)?.limitMinor(for: BudgetPeriod(span: $0)) }
    let balance = deposited - withdrawn
    let headroom = balance + Int128(borrowing ?? 0)
    return SavingsBalance(
      currency: currency, depositedMinor: Int64(clamping: deposited), withdrawnMinor: Int64(clamping: withdrawn), balanceMinor: Int64(clamping: balance),
      borrowingMinor: borrowing, availableMinor: Int64(clamping: max(0, headroom)),
      standing: balance < 0 ? .repaying(owedMinor: Int64(clamping: -balance)) : .saving, headroom: headroom)
  }
}

/// The deposits in one currency of the closes of periods starting in one calendar month.
public struct SavingsMonth: Sendable, Hashable {
  /// The month's first day.
  public let month: LocalDate
  public let depositedMinor: Int64
  /// The closes recorded for the month, those that put nothing in included.
  public let closes: Int

  static func history(_ book: SavingsBook, currency: CurrencyCode) -> [SavingsMonth] {
    var totals = [LocalDate: (deposited: Int128, closes: Int)]()
    for (key, close) in book.budgets.closes where close.currency == currency {
      guard let month = LocalDate(year: key.periodStart.year, month: key.periodStart.month, day: 1) else { continue }
      var entry = totals[month] ?? (0, 0)
      entry.closes += 1
      entry.deposited += Int128(max(0, close.depositedMinor))
      totals[month] = entry
    }
    return totals.sorted { $0.key < $1.key }.map { SavingsMonth(month: $0.key, depositedMinor: Int64(clamping: $0.value.deposited), closes: $0.value.closes) }
  }
}
