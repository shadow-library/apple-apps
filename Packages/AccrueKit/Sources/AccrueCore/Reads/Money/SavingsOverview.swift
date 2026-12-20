import Foundation
import ShadowCore
import ShadowStore

extension BudgetPeriodStanding {
  /// What a monthly budget's month is measured against for its deposit: the limit, or the typical month times `SavingsRules.referenceThousandths`
  /// (halves up) when that is lower. Nil for a trip, a budget without a limit and a calibrating one, which deposit nothing.
  public var depositReferenceMinor: Int64? {
    guard budget.record.period == .monthly else { return nil }
    return Self.depositReference(limitMinor: limitMinor, history: history)
  }

  static func depositReference(limitMinor: Int64?, history: BudgetHistory?) -> Int64? {
    guard let limit = limitMinor, case .known(let typical, _)? = history?.typical else { return nil }
    return min(limit, Int64(clamping: Exact.roundHalfUp(Int128(typical) * Int128(SavingsRules.referenceThousandths), 1000)))
  }

  /// What the month would deposit if it ended as it is going: the reference less the projected spending, never below zero; nil without a reference.
  public var projectedDepositMinor: Int64? {
    depositReferenceMinor.map { max(0, Int64(clamping: Int128($0) - Int128(projectedMinor ?? spend.spentMinor))) }
  }
}

/// One currency's savings and the goals they fill, on the account's day.
public struct SavingsPot: Sendable, Hashable, Identifiable {
  public let today: LocalDate
  public let balance: SavingsBalance
  /// Deposits by month, oldest first.
  public let history: [SavingsMonth]
  public let pace: SavingsPace
  public let allocation: SavingsAllocation
  /// One per active goal, in fill order.
  public let forecasts: [GoalForecast]
  /// What the monthly budget in the currency is on pace to deposit when this month closes: kept apart from savings, since nothing is deposited until
  /// then. Nil without a budget past its calibration.
  public let projectedMinor: Int64?

  public var currency: CurrencyCode { balance.currency }
  public var id: CurrencyCode { currency }

  public func forecast(of goal: UUID) -> GoalForecast? {
    forecasts.first { $0.goal == goal }
  }

  static func make(_ book: SavingsBook, currency: CurrencyCode, standings: BudgetStandings) throws(FinanceError) -> SavingsPot {
    let today = standings.today
    guard let currentMonth = LocalDate(year: today.year, month: today.month, day: 1) else { throw .dateOutOfRange }
    let balance = SavingsBalance.make(book, currency: currency, today: today)
    let history = SavingsMonth.history(book, currency: currency)
    let pace = SavingsPace.make(book, currency: currency, history: history, today: today)
    let withdrawals = book.withdrawals(in: currency)
    let allocation = SavingsAllocation.make(balanceMinor: balance.balanceMinor, goals: book.goals, currency: currency, withdrawals: withdrawals)
    let inputs = GoalForecast.Inputs(
      today: today, currentMonth: currentMonth, pace: pace, allocation: allocation,
      undelayed: undelayed(book, balance: balance, withdrawals: withdrawals, currentMonth: currentMonth),
      levers: levers(book, currency: currency, currentMonth: currentMonth))
    let budget = book.budgets.budgets.monthly(in: currency).flatMap { standings.standing(of: $0.id) }
    return SavingsPot(
      today: today, balance: balance, history: history, pace: pace, allocation: allocation, forecasts: GoalForecast.make(inputs),
      projectedMinor: budget?.projectedDepositMinor)
  }

  /// This month's withdrawals that bought no goal (none named, or one deleted or abandoned), put back: the allocation as it would stand without them.
  private static func undelayed(
    _ book: SavingsBook, balance: SavingsBalance, withdrawals: [SavingsWithdrawal], currentMonth: LocalDate
  ) -> (allocation: SavingsAllocation, cause: UUID, withdrawnMinor: Int64)? {
    let buying = Set(book.goals.filter { $0.state == .known(.active) || $0.state == .known(.bought) }.map(\.id))
    let general = withdrawals.filter { withdrawal in
      withdrawal.occurredOn.monthIndex == currentMonth.monthIndex && !(withdrawal.goal.map(buying.contains) ?? false)
    }
    let cause = general.max { first, second in
      if first.minor != second.minor { return first.minor < second.minor }
      if first.occurredOn != second.occurredOn { return first.occurredOn < second.occurredOn }
      return first.expense.uuidString < second.expense.uuidString
    }
    guard let cause else { return nil }
    let total = general.reduce(Int128(0)) { $0 + Int128($1.minor) }
    let without = Set(general.map(\.expense))
    let allocation = SavingsAllocation.make(
      balanceMinor: Int64(clamping: Int128(balance.balanceMinor) + total), goals: book.goals, currency: balance.currency,
      withdrawals: withdrawals.filter { !without.contains($0.expense) })
    return (allocation, cause.expense, Int64(clamping: total))
  }

  /// The categories a lever may name, by key: neither essential nor uncategorised, with the saving `SavingsRules.leverThousandths` less of their mean
  /// monthly spending would bring, rounded down. Spending is each expense in the currency without its savings part; the months with none count as zero.
  private static func levers(_ book: SavingsBook, currency: CurrencyCode, currentMonth: LocalDate) -> [(category: CategoryKey, savingMinor: Int64)] {
    guard let from = currentMonth.adding(months: -SavingsRules.leverMonths) else { return [] }
    var totals = [CategoryKey: Int128]()
    for expense in book.budgets.assignments.expenses where expense.currency == currency && expense.occurredOn >= from && expense.occurredOn < currentMonth {
      guard expense.category != MoneyBook.uncategorised, !book.essentials.isEssential(expense.category) else { continue }
      totals[expense.category, default: 0] += Int128(expense.budgetPortionMinor)
    }
    return totals.sorted { $0.key.key < $1.key.key }.compactMap { category, total in
      let mean = Exact.roundHalfUp(total, Int128(SavingsRules.leverMonths))
      let saving = Int64(clamping: Exact.floorDivide(mean * Int128(SavingsRules.leverThousandths), 1000))
      return saving > 0 ? (category, saving) : nil
    }
  }
}

/// Savings, one pot per currency: nothing moves between them.
public struct SavingsOverview: Sendable, Hashable {
  public let today: LocalDate
  /// In the budgets' order (`SavingsBook.currencies`).
  public let pots: [SavingsPot]
  public let unreadableGoals: Int

  public func pot(in currency: CurrencyCode?) -> SavingsPot? {
    pots.first { $0.currency == currency }
  }

  public static func make(_ book: SavingsBook, today: LocalDate) throws(FinanceError) -> SavingsOverview {
    let standings = try BudgetStandings.make(book.budgets, today: today)
    return SavingsOverview(
      today: today, pots: try book.currencies.map { currency throws(FinanceError) in try SavingsPot.make(book, currency: currency, standings: standings) },
      unreadableGoals: book.unreadableGoals)
  }
}

public enum SavingsReads {
  public static func overview(in store: VaultStore, today: LocalDate) async throws(AccrueReadError) -> SavingsOverview {
    try await readCall { () async throws(StoreError) in
      try await store.read { transaction in try build(try SavingsBook.load(from: transaction), today: today) }
    }
  }

  public static func observeOverview(in store: VaultStore, today: LocalDate) -> AsyncThrowingStream<SavingsOverview, any Error> {
    ReadObservation.observe(store, { transaction in try SavingsBook.load(from: transaction) }, build: { book in try build(book, today: today) })
  }

  private static func build(_ book: SavingsBook, today: LocalDate) throws(AccrueReadError) -> SavingsOverview {
    do throws(FinanceError) {
      return try SavingsOverview.make(book, today: today)
    } catch {
      throw .finance(error)
    }
  }
}
