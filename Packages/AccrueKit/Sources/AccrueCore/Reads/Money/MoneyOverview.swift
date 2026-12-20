import Foundation
import ShadowStore

/// One currency's spending in a period.
public struct CurrencySpend: Sendable, Hashable, Identifiable {
  public let currency: CurrencyCode
  public let count: Int
  public let totalMinor: Int64
  /// The part dated in the days `RangeSpend.comparison` is set against: up to today for the current period, all of it for a past one.
  public let soFarMinor: Int64
  public let previousMinor: Int64
  public let delta: Fraction?
  /// The total over the days that hold an expense in the currency, halves up; zero when none does.
  public let averagePerDayMinor: Int64
  public let daysLogged: Int
  /// Categories with at least one expense, largest first.
  public let categories: [CategorySlice]

  public var id: CurrencyCode { currency }
}

public struct RangeSpend: Sendable, Hashable {
  public let range: FinanceRange
  public let period: DateSpan
  /// The period holds today: its delta compares the days up to today with the same stretch of the previous period. A past period compares in whole
  /// with the whole period before it.
  public let isCurrent: Bool
  public let comparison: DateSpan?
  /// Every monthly budget's currency, spent in or not, then any other the period spent in.
  public let currencies: [CurrencySpend]

  public func spend(in currency: CurrencyCode?) -> CurrencySpend? {
    currencies.first { $0.currency == currency }
  }

  static func make(_ range: FinanceRange, period: DateSpan, book: MoneyBook, budgets: Budgets, today: LocalDate) throws(FinanceError) -> RangeSpend {
    let isCurrent = period.contains(today)
    let comparison = isCurrent ? range.previousStretch(before: today) : range.period(-1, from: period.start)
    let inRange = book.expenses.filter { period.contains($0.occurredOn) }
    let before = book.expenses.filter { comparison?.contains($0.occurredOn) == true }
    let currencies = try budgets.ordered(budgets.currencies + inRange.map(\.currency)).map { currency throws(FinanceError) in
      let own = inRange.filter { $0.currency == currency }
      let total = try MoneyAmount.sum(of: own, in: currency)
      let soFar = isCurrent ? try MoneyAmount.sum(of: own.filter { $0.occurredOn <= today }, in: currency) : total
      let previous = try MoneyAmount.sum(of: before.filter { $0.currency == currency }, in: currency)
      let days = Set(own.map(\.occurredOn)).count
      return CurrencySpend(
        currency: currency, count: own.count, totalMinor: total, soFarMinor: soFar, previousMinor: previous, delta: SpendDelta.fraction(current: soFar, previous: previous),
        averagePerDayMinor: days > 0 ? Int64(clamping: Exact.roundHalfUp(Int128(total), Int128(days))) : 0, daysLogged: days,
        categories: try book.breakdown(own, in: currency).filter { $0.count > 0 })
    }
    return RangeSpend(range: range, period: period, isCurrent: isCurrent, comparison: comparison, currencies: currencies)
  }
}

/// What the Money screen shows as it stands now, whatever period is browsed: the subscriptions' cost and which one needs the owner next, the monthly budgets'
/// currency most used lately, and the money records this build cannot read.
public struct MoneyOverview: Sendable, Hashable {
  public let subscriptions: [SubscriptionTotals]
  /// Nil without a monthly budget.
  public let usualCurrency: CurrencyCode?
  public let unreadable: Int

  public func subscriptions(in currency: CurrencyCode) -> SubscriptionTotals {
    subscriptions.first { $0.currency == currency } ?? .none(in: currency)
  }

  static func make(_ source: OverviewSource, today: LocalDate) throws(FinanceError) -> MoneyOverview {
    let subscriptions = try SubscriptionsOverview.make(source.book, budgets: source.budgets.budgets, today: today)
    let defaults = ExpenseDefaults(budgets: source.budgets.budgets, expenses: source.book.expenses)
    return MoneyOverview(
      subscriptions: subscriptions.totals, usualCurrency: defaults.monthlyCurrency(on: today), unreadable: source.book.unreadable)
  }
}

public enum MoneyReads {
  public static func overview(in store: VaultStore, today: LocalDate) async throws(AccrueReadError) -> MoneyOverview {
    try await read(store, OverviewSource.load) { source throws(FinanceError) in try MoneyOverview.make(source, today: today) }
  }

  public static func observeOverview(in store: VaultStore, today: LocalDate) -> AsyncThrowingStream<MoneyOverview, any Error> {
    observe(store, OverviewSource.load) { source throws(FinanceError) in try MoneyOverview.make(source, today: today) }
  }

  public static func period(in store: VaultStore, range: FinanceRange, anchor: LocalDate?, today: LocalDate) async throws(AccrueReadError) -> MoneyPeriod {
    try await read(store, OverviewSource.load) { source throws(FinanceError) in
      try MoneyPeriod.make(source.book, budgets: source.budgets, range: range, anchor: anchor, today: today)
    }
  }

  public static func observePeriod(in store: VaultStore, range: FinanceRange, anchor: LocalDate?, today: LocalDate) -> AsyncThrowingStream<MoneyPeriod, any Error> {
    observe(store, OverviewSource.load) { source throws(FinanceError) in
      try MoneyPeriod.make(source.book, budgets: source.budgets, range: range, anchor: anchor, today: today)
    }
  }

  public static func budgetStandings(in store: VaultStore, today: LocalDate) async throws(AccrueReadError) -> BudgetStandings {
    try await read(store, BudgetBook.load) { book throws(FinanceError) in try BudgetStandings.make(book, today: today) }
  }

  public static func observeBudgetStandings(in store: VaultStore, today: LocalDate) -> AsyncThrowingStream<BudgetStandings, any Error> {
    observe(store, BudgetBook.load) { book throws(FinanceError) in try BudgetStandings.make(book, today: today) }
  }

  public static func expenses(in store: VaultStore, matching query: ExpenseQuery) async throws(AccrueReadError) -> ExpenseListing {
    try await read(store, OverviewSource.load) { source throws(FinanceError) in try ExpenseListing.make(source.book, budgets: source.budgets, query: query) }
  }

  public static func observeExpenses(in store: VaultStore, matching query: ExpenseQuery) -> AsyncThrowingStream<ExpenseListing, any Error> {
    observe(store, OverviewSource.load) { source throws(FinanceError) in try ExpenseListing.make(source.book, budgets: source.budgets, query: query) }
  }

  public static func expenseFilterOptions(in store: VaultStore, today: LocalDate) async throws(AccrueReadError) -> ExpenseFilterOptions {
    try await read(store, OverviewSource.load) { source throws(FinanceError) in try ExpenseFilterOptions.make(source.book, budgets: source.budgets, today: today) }
  }

  public static func observeExpenseFilterOptions(in store: VaultStore, today: LocalDate) -> AsyncThrowingStream<ExpenseFilterOptions, any Error> {
    observe(store, OverviewSource.load) { source throws(FinanceError) in try ExpenseFilterOptions.make(source.book, budgets: source.budgets, today: today) }
  }

  /// The last twelve months of `budget`, or of the first monthly budget when it is not a live one; nil without any.
  public static func trend(of budget: UUID?, in store: VaultStore, today: LocalDate) async throws(AccrueReadError) -> BudgetTrend? {
    try await read(store, BudgetBook.load) { book throws(FinanceError) in try BudgetTrend.make(book, budget: budget, today: today) }
  }

  public static func observeTrend(of budget: UUID?, in store: VaultStore, today: LocalDate) -> AsyncThrowingStream<BudgetTrend?, any Error> {
    observe(store, BudgetBook.load) { book throws(FinanceError) in try BudgetTrend.make(book, budget: budget, today: today) }
  }

  public static func subscriptions(in store: VaultStore, today: LocalDate) async throws(AccrueReadError) -> SubscriptionsOverview {
    try await read(store, OverviewSource.load) { source throws(FinanceError) in try SubscriptionsOverview.make(source.book, budgets: source.budgets.budgets, today: today) }
  }

  public static func observeSubscriptions(in store: VaultStore, today: LocalDate) -> AsyncThrowingStream<SubscriptionsOverview, any Error> {
    observe(store, OverviewSource.load) { source throws(FinanceError) in try SubscriptionsOverview.make(source.book, budgets: source.budgets.budgets, today: today) }
  }

  public static func categories(in store: VaultStore, today: LocalDate) async throws(AccrueReadError) -> CategoriesOverview {
    try await read(store, OverviewSource.load) { source throws(FinanceError) in try CategoriesOverview.make(source.book, budgets: source.budgets.budgets, today: today) }
  }

  public static func history(of expense: UUID, in store: VaultStore) async throws(AccrueReadError) -> ExpenseHistory {
    try await readCall { () async throws(StoreError) in try await store.read { transaction in try ExpenseHistory.read(expense, in: transaction) } }
  }

  public static func observeHistory(of expense: UUID, in store: VaultStore) -> AsyncThrowingStream<ExpenseHistory, any Error> {
    ReadObservation.observe(store, { transaction in try ExpenseHistory.read(expense, in: transaction) }, build: { $0 })
  }

  private static func read<Source, Value: Sendable>(
    _ store: VaultStore, _ load: @escaping @Sendable (ReadTransaction) throws(AccrueReadError) -> Source, _ make: @escaping @Sendable (Source) throws(FinanceError) -> Value
  ) async throws(AccrueReadError) -> Value {
    try await readCall { () async throws(StoreError) in
      try await store.read { transaction in try build(try load(transaction), make) }
    }
  }

  private static func observe<Source: Sendable & Equatable, Value: Sendable & Equatable>(
    _ store: VaultStore, _ load: @escaping @Sendable (ReadTransaction) throws(AccrueReadError) -> Source, _ make: @escaping @Sendable (Source) throws(FinanceError) -> Value
  ) -> AsyncThrowingStream<Value, any Error> {
    ReadObservation.observe(store, { transaction in try load(transaction) }, build: { source in try build(source, make) })
  }

  private static func build<Source, Value>(_ source: Source, _ make: (Source) throws(FinanceError) -> Value) throws(AccrueReadError) -> Value {
    do throws(FinanceError) {
      return try make(source)
    } catch {
      throw .finance(error)
    }
  }
}

/// A period's two parts, read in one transaction so its budgets and its totals see the same expenses.
struct OverviewSource: Sendable, Equatable {
  let book: MoneyBook
  let budgets: BudgetBook

  static func load(from transaction: ReadTransaction) throws(AccrueReadError) -> OverviewSource {
    let book = try MoneyBook.load(from: transaction)
    return OverviewSource(book: book, budgets: try BudgetBook.load(from: transaction))
  }
}
