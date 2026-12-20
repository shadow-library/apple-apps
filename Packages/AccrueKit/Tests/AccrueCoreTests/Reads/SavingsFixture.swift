import Foundation
import ShadowCore
import ShadowStore

@testable import AccrueCore

enum SavingsFixture {
  private typealias F = BudgetStandingsFixture

  /// A Saturday in November 2026; the main budget was created in January, so its months from March on can deposit.
  static let today = F.today
  static let eur = F.eur
  static let usd = F.usd

  static func goalID(_ number: Int) -> UUID {
    AccrueStoreFixture.uuid(String(format: "0190f3a0-0000-7000-8000-%012x", 0xD000 + number))
  }

  static func date(_ text: String) -> LocalDate {
    MoneyReadsFixture.date(text)
  }

  static func main(limitMinor: Int64? = 100_000, currency: CurrencyCode = eur, createdOn: String = "2026-01-01") -> BudgetRecord {
    F.main(limitMinor: limitMinor, currency: currency, createdOn: createdOn)
  }

  static func deposit(
    _ month: String, _ amountMinor: Int64, budget: UUID = MoneyReadsFixture.mainID, currency: CurrencyCode = eur, spentMinor: Int64 = 50_000, limitMinor: Int64? = 100_000
  ) -> PeriodCloseRecord {
    let start = date(month + "-01")
    return PeriodCloseRecord(
      budget: budget, periodStart: start,
      close: PeriodClose(
        depositedMinor: amountMinor, currency: currency, closedOn: start.adding(months: 1) ?? start, spentMinor: spentMinor, limitMinor: limitMinor,
        medianExpenseMinor: 2_000))
  }

  static func goal(
    _ number: Int, target: Int64, rank: String, createdOn: String = "2026-10-01", state: SavingsGoalState = .active, targetDate: String? = nil,
    currency: CurrencyCode = eur
  ) -> SavingsGoalRecord {
    guard let rank = ListRank(rank) else { preconditionFailure("\(rank) is a rank") }
    return SavingsGoalRecord(
      id: goalID(number), name: "Goal \(number)", symbol: "star", targetMinor: target, currency: currency, targetDate: targetDate.map(date), rank: rank,
      createdOn: date(createdOn), state: .known(state))
  }

  static func expense(
    _ number: Int, _ amountMinor: Int64, _ currency: CurrencyCode = eur, on day: String, category: String = "food", fromSavingsMinor: Int64? = nil, goal: UUID? = nil
  ) -> ExpenseRecord {
    ExpenseRecord(
      id: MoneyReadsFixture.id(number), amountMinor: amountMinor, currency: currency, occurredOn: date(day), category: MoneyReadsFixture.category(category),
      fromSavingsMinor: fromSavingsMinor, goal: goal, loggedAtMillis: MoneyReadsFixture.millis(date(day)))
  }

  static func book(
    budgets: [BudgetRecord] = [main()], expenses: [ExpenseRecord] = [], deposits: [PeriodCloseRecord] = [],
    goals: [SavingsGoalRecord] = [], categories: [ExpenseCategoryRecord] = [], settings: AccountSettingsRecord = AccountSettingsRecord()
  ) -> SavingsBook {
    let budgetBook = F.book(
      budgets: budgets, expenses: expenses,
      closes: Dictionary(deposits.map { ($0.closeKey, $0.close) }) { first, _ in first },
      settings: settings)
    return SavingsBook(budgets: budgetBook, budgetRecords: budgets, goals: goals, essentials: CategoryEssentials(records: categories))
  }

  static func overview(_ book: SavingsBook, today: LocalDate = today) throws -> SavingsOverview {
    try SavingsOverview.make(book, today: today)
  }

  static func pot(_ book: SavingsBook, currency: CurrencyCode = eur, today: LocalDate = today) throws -> SavingsPot {
    guard let pot = try overview(book, today: today).pot(in: currency) else { throw AccrueFixtureError(description: "\(currency) has a pot") }
    return pot
  }

  /// Three closed months, August to October, depositing 10 000 each, the pace of every forecast test unless it says otherwise.
  static let steadyDeposits = [deposit("2026-08", 10_000), deposit("2026-09", 10_000), deposit("2026-10", 10_000)]
}
