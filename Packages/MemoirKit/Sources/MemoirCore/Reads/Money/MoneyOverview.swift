import Foundation
import ShadowStore

public struct RangeSpend: Sendable, Hashable {
  public let range: FinanceRange
  public let period: DateSpan
  /// The period holds today: its delta compares the days up to today with the same stretch of the previous period. A past period compares in whole
  /// with the whole period before it.
  public let isCurrent: Bool
  public let spent: HomeTotal
  /// The days of the period that `comparison` is set against: up to today for the current period, all of them for a past one.
  public let spentSoFarMinor: Int64
  public let comparison: DateSpan?
  public let previousMinor: Int64
  public let delta: Fraction?
  /// `spent` over the days that hold an expense, halves up; zero when none does.
  public let averagePerDayMinor: Int64
  public let daysLogged: Int
  /// Categories with at least one expense, largest first.
  public let categories: [CategorySlice]
  /// Each currency spent in, largest first in the home currency when every one converts, else by code.
  public let currencies: [CurrencyTotal]
  /// Each currency's own categories, exactly as spent, in the order of `currencies`.
  public let breakdowns: [CurrencyBreakdown]

  static func make(_ range: FinanceRange, period: DateSpan, book: MoneyBook, converter: HomeConverter, today: LocalDate) throws(FinanceError) -> RangeSpend {
    let isCurrent = period.contains(today)
    let inRange = book.expenses.filter { period.contains($0.occurredOn) }
    let spent = try HomeTotal(home: converter.home, expenses: inRange, converter: converter)
    let soFar = isCurrent ? try HomeTotal(home: converter.home, expenses: inRange.filter { $0.occurredOn <= today }, converter: converter) : spent
    let comparison = isCurrent ? range.previousStretch(before: today) : range.period(-1, from: period.start)
    let previous = try comparison.map { span throws(FinanceError) in
      try HomeTotal(home: converter.home, expenses: book.expenses.filter { span.contains($0.occurredOn) }, converter: converter).totalMinor
    }
    let daysLogged = Set(inRange.map(\.occurredOn)).count
    let average = daysLogged > 0 ? Int64(clamping: Exact.roundHalfUp(Int128(spent.totalMinor), Int128(daysLogged))) : 0
    let currencies = try book.currencyTotals(inRange, converter: converter)
    return RangeSpend(
      range: range, period: period, isCurrent: isCurrent, spent: spent, spentSoFarMinor: soFar.totalMinor, comparison: comparison, previousMinor: previous ?? 0,
      delta: SpendDelta.fraction(current: soFar.totalMinor, previous: previous ?? 0), averagePerDayMinor: average, daysLogged: daysLogged,
      categories: try book.breakdown(inRange, converter: converter).filter { $0.count > 0 }, currencies: currencies,
      breakdowns: try currencies.map { total throws(FinanceError) in
        CurrencyBreakdown(currency: total.currency, categories: try book.breakdown(inRange, in: total.currency).filter { $0.count > 0 })
      })
  }
}

/// What the Money screen shows as it stands now, whatever period is browsed: the subscriptions' monthly cost, which one needs the owner next, and
/// the money records this build cannot read.
public struct MoneyOverview: Sendable, Hashable {
  public let home: CurrencyCode
  public let subscriptions: SubscriptionTotals
  public let highlight: SubscriptionHighlight?
  public let unreadable: Int

  /// `nil` until the vault has its settings, which name the home currency.
  public static func make(_ book: MoneyBook, today: LocalDate) throws(FinanceError) -> MoneyOverview? {
    guard let settings = book.settings else { return nil }
    let subscriptions = try SubscriptionsOverview.make(book, today: today)
    return MoneyOverview(
      home: settings.defaultCurrency, subscriptions: subscriptions?.totals ?? .empty, highlight: subscriptions?.highlight, unreadable: book.unreadable)
  }
}

public enum MoneyReads {
  public static func overview(in stores: MemoirStores, today: LocalDate) async throws(MemoirReadError) -> MoneyOverview? {
    try await read(stores) { book throws(FinanceError) in try MoneyOverview.make(book, today: today) }
  }

  public static func observeOverview(in stores: MemoirStores, today: LocalDate) -> AsyncThrowingStream<MoneyOverview?, any Error> {
    observe(stores) { book throws(FinanceError) in try MoneyOverview.make(book, today: today) }
  }

  public static func period(in stores: MemoirStores, range: FinanceRange, anchor: LocalDate?, today: LocalDate) async throws(MemoirReadError) -> MoneyPeriod? {
    try await read(stores, OverviewSource.load) { source throws(FinanceError) in
      try MoneyPeriod.make(source.book, budgets: source.budgets, range: range, anchor: anchor, today: today)
    }
  }

  public static func observePeriod(in stores: MemoirStores, range: FinanceRange, anchor: LocalDate?, today: LocalDate) -> AsyncThrowingStream<MoneyPeriod?, any Error> {
    observe(stores, OverviewSource.load) { source throws(FinanceError) in
      try MoneyPeriod.make(source.book, budgets: source.budgets, range: range, anchor: anchor, today: today)
    }
  }

  public static func budgetStandings(in stores: MemoirStores, today: LocalDate) async throws(MemoirReadError) -> BudgetStandings? {
    try await read(stores, BudgetBook.load) { book throws(FinanceError) in try BudgetStandings.make(book, today: today) }
  }

  public static func observeBudgetStandings(in stores: MemoirStores, today: LocalDate) -> AsyncThrowingStream<BudgetStandings?, any Error> {
    observe(stores, BudgetBook.load) { book throws(FinanceError) in try BudgetStandings.make(book, today: today) }
  }

  public static func expenses(in stores: MemoirStores, matching query: ExpenseQuery) async throws(MemoirReadError) -> ExpenseListing {
    try await read(stores, OverviewSource.load) { source throws(FinanceError) in try ExpenseListing.make(source.book, budgets: source.budgets, query: query) }
  }

  public static func observeExpenses(in stores: MemoirStores, matching query: ExpenseQuery) -> AsyncThrowingStream<ExpenseListing, any Error> {
    observe(stores, OverviewSource.load) { source throws(FinanceError) in try ExpenseListing.make(source.book, budgets: source.budgets, query: query) }
  }

  public static func expenseFilterOptions(in stores: MemoirStores, today: LocalDate) async throws(MemoirReadError) -> ExpenseFilterOptions? {
    try await read(stores, OverviewSource.load) { source throws(FinanceError) in try ExpenseFilterOptions.make(source.book, budgets: source.budgets, today: today) }
  }

  public static func observeExpenseFilterOptions(in stores: MemoirStores, today: LocalDate) -> AsyncThrowingStream<ExpenseFilterOptions?, any Error> {
    observe(stores, OverviewSource.load) { source throws(FinanceError) in try ExpenseFilterOptions.make(source.book, budgets: source.budgets, today: today) }
  }

  /// The last twelve months of `budget`, or of Home when it is not a live monthly budget.
  public static func trend(of budget: UUID?, in stores: MemoirStores, today: LocalDate) async throws(MemoirReadError) -> BudgetTrend? {
    try await read(stores, BudgetBook.load) { book throws(FinanceError) in try BudgetTrend.make(book, budget: budget, today: today) }
  }

  public static func observeTrend(of budget: UUID?, in stores: MemoirStores, today: LocalDate) -> AsyncThrowingStream<BudgetTrend?, any Error> {
    observe(stores, BudgetBook.load) { book throws(FinanceError) in try BudgetTrend.make(book, budget: budget, today: today) }
  }

  public static func subscriptions(in stores: MemoirStores, today: LocalDate) async throws(MemoirReadError) -> SubscriptionsOverview? {
    try await read(stores) { book throws(FinanceError) in try SubscriptionsOverview.make(book, today: today) }
  }

  public static func observeSubscriptions(in stores: MemoirStores, today: LocalDate) -> AsyncThrowingStream<SubscriptionsOverview?, any Error> {
    observe(stores) { book throws(FinanceError) in try SubscriptionsOverview.make(book, today: today) }
  }

  public static func categories(in stores: MemoirStores, today: LocalDate) async throws(MemoirReadError) -> CategoriesOverview {
    try await read(stores) { book throws(FinanceError) in try CategoriesOverview.make(book, today: today) }
  }

  public static func observeCategories(in stores: MemoirStores, today: LocalDate) -> AsyncThrowingStream<CategoriesOverview, any Error> {
    observe(stores) { book throws(FinanceError) in try CategoriesOverview.make(book, today: today) }
  }

  public static func history(of expense: UUID, in stores: MemoirStores) async throws(MemoirReadError) -> ExpenseHistory {
    try await readCall { () async throws(StoreError) in try await stores.main.read { transaction in try ExpenseHistory.read(expense, in: transaction) } }
  }

  public static func observeHistory(of expense: UUID, in stores: MemoirStores) -> AsyncThrowingStream<ExpenseHistory, any Error> {
    ReadObservation.observe(ObservedRead(stores.main) { transaction in try ExpenseHistory.read(expense, in: transaction) }) { $0 }
  }

  private static func read<Value: Sendable>(_ stores: MemoirStores, _ make: @escaping @Sendable (MoneyBook) throws(FinanceError) -> Value) async throws(MemoirReadError)
    -> Value
  {
    try await read(stores, MoneyBook.load, make)
  }

  private static func read<Source, Value: Sendable>(
    _ stores: MemoirStores, _ load: @escaping @Sendable (ReadTransaction) throws(MemoirReadError) -> Source, _ make: @escaping @Sendable (Source) throws(FinanceError) -> Value
  ) async throws(MemoirReadError) -> Value {
    try await readCall { () async throws(StoreError) in
      try await stores.main.read { transaction in try build(try load(transaction), make) }
    }
  }

  private static func observe<Value: Sendable & Equatable>(_ stores: MemoirStores, _ make: @escaping @Sendable (MoneyBook) throws(FinanceError) -> Value)
    -> AsyncThrowingStream<Value, any Error>
  {
    observe(stores, MoneyBook.load, make)
  }

  private static func observe<Source: Sendable & Equatable, Value: Sendable & Equatable>(
    _ stores: MemoirStores, _ load: @escaping @Sendable (ReadTransaction) throws(MemoirReadError) -> Source, _ make: @escaping @Sendable (Source) throws(FinanceError) -> Value
  ) -> AsyncThrowingStream<Value, any Error> {
    ReadObservation.observe(ObservedRead(stores.main) { transaction in try load(transaction) }) { source in try build(source, make) }
  }

  private static func build<Source, Value>(_ source: Source, _ make: (Source) throws(FinanceError) -> Value) throws(MemoirReadError) -> Value {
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

  static func load(from transaction: ReadTransaction) throws(MemoirReadError) -> OverviewSource {
    let book = try MoneyBook.load(from: transaction)
    return OverviewSource(book: book, budgets: try BudgetBook.load(from: transaction))
  }
}
