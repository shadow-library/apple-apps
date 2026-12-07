import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Expense query", TestTimeLimit.quick)
struct ExpenseQueryTests {
  private typealias F = BudgetStandingsFixture

  private static let tripID = F.id(3)
  private static let dollarsID = F.id(4)
  private static let november = DateSpan.month(of: F.today)!
  private static let receipt = MoneyReadsFixture.id(500)

  private static func expense(
    _ number: Int, _ amountMinor: Int64, _ currency: CurrencyCode, on date: String, category: String = "food", merchant: String? = nil, note: String? = nil,
    hour: Int = 12
  ) -> ExpenseRecord {
    var expense = F.expense(number, amountMinor, currency, on: date, hour: hour)
    expense.category = MoneyReadsFixture.category(category)
    expense.merchant = merchant
    expense.note = note
    return expense
  }

  /// EUR home, a pound trip on November 18 to 20 and a dollar monthly budget. Expense 4 has a receipt and a refund of 2.00, 5 is a subscription's
  /// charge, 6 drew 1.00 on savings, and 8 names a category the vault does not know.
  private static let expenses: [ExpenseRecord] = {
    var receipted = expense(4, 800, F.eur, on: "2026-11-02", category: "groceries")
    receipted.receipt = receipt
    var charge = expense(5, 999, F.eur, on: "2026-11-05", category: "subs")
    charge.cycle = ExpenseCycleSeed(subscription: MoneyReadsFixture.id(600), amountMinor: 999, occurredOn: MoneyReadsFixture.date("2026-11-05"), category: charge.category)
    var saved = expense(6, 400, F.eur, on: "2026-10-15")
    saved.fromSavingsMinor = 100
    return [
      expense(1, 1_200, F.eur, on: "2026-11-20", merchant: "Café Rot", note: "Lunch"), expense(2, 5_000, F.usd, on: "2026-11-19", category: "shopping", hour: 9),
      expense(3, 30_000, F.gbp, on: "2026-11-19", category: "transport", note: "Train", hour: 10), receipted, charge, saved,
      expense(7, 2_000, F.gbp, on: "2026-11-19", hour: 11), expense(8, 300, F.eur, on: "2026-11-03", category: "mystery"),
    ]
  }()

  private static let rates = [MoneyReadsFixture.rate("USD", "EUR", on: "2026-11-19", "0.9"), MoneyReadsFixture.rate("GBP", "EUR", on: "2026-11-19", "1.15")]

  private static func books(_ expenses: [ExpenseRecord] = expenses, rates: [FxRateRecord] = rates) -> (MoneyBook, BudgetBook) {
    let book = MoneyBook(settings: MoneyReadsFixture.settings(), expenses: expenses, rates: rates, refundedMinor: [MoneyReadsFixture.id(4): 200])
    let budgets = F.book(
      budgets: [F.home(), F.trip(3, F.gbp, limitMinor: 50_000, from: "2026-11-18", through: "2026-11-20"), F.monthly(4, F.usd, limitMinor: 100_000)],
      expenses: expenses, rates: rates)
    return (book, budgets)
  }

  private static func listing(_ filter: ExpenseFilter = ExpenseFilter(), search: String = "", sort: ExpenseSort = .newest, page: PageRequest = .all) throws
    -> ExpenseListing
  {
    let (book, budgets) = books()
    return try ExpenseListing.make(book, budgets: budgets, query: ExpenseQuery(filter: filter, search: search, sort: sort, page: page))
  }

  private static func ids(_ filter: ExpenseFilter, search: String = "", sort: ExpenseSort = .newest) throws -> [UUID] {
    try listing(filter, search: search, sort: sort).rows.items.map(\.expense.id)
  }

  private static func numbers(_ numbers: Int...) -> [UUID] {
    numbers.map(MoneyReadsFixture.id)
  }

  @Test func shouldListEveryExpenseNewestFirstWithoutAFilter() throws {
    #expect(try Self.ids(ExpenseFilter()) == Self.numbers(1, 7, 3, 2, 5, 8, 4, 6), "by day, then the time each was logged, both descending")
    #expect(ExpenseFilter().narrowsOnlyByDate)
  }

  @Test func shouldKeepTheDaysOfASpanOrATripAsItHasThemNow() throws {
    #expect(try Self.ids(ExpenseFilter(dates: .span(Self.november))) == Self.numbers(1, 7, 3, 2, 5, 8, 4))
    #expect(try Self.ids(ExpenseFilter(dates: .trip(Self.tripID))) == Self.numbers(1, 7, 3, 2), "every expense dated in the trip, in any currency")
    #expect(try Self.ids(ExpenseFilter(dates: .trip(F.id(99)))).isEmpty, "a trip that is gone lists nothing rather than everything")
    #expect(try Self.ids(ExpenseFilter(dates: .trip(HomeBudget.id))).isEmpty, "a monthly budget has no dates of its own")
  }

  @Test func shouldAdmitAnyOfSeveralCurrenciesBudgetsAndCategories() throws {
    #expect(try Self.ids(ExpenseFilter(currencies: [F.gbp, F.usd])) == Self.numbers(7, 3, 2))
    #expect(try Self.ids(ExpenseFilter(budgets: [Self.tripID])) == Self.numbers(7, 3), "a trip counts only its own currency")
    #expect(try Self.ids(ExpenseFilter(budgets: [Self.dollarsID])) == Self.numbers(2))
    #expect(try Self.ids(ExpenseFilter(budgets: [HomeBudget.id])) == Self.numbers(1, 5, 8, 4, 6), "Home by its fixed id, written or not")
    #expect(try Self.ids(ExpenseFilter(budgets: [HomeBudget.id, Self.dollarsID])) == Self.numbers(1, 2, 5, 8, 4, 6))
    #expect(try Self.ids(ExpenseFilter(categories: [MoneyReadsFixture.category("transport"), MoneyReadsFixture.category("groceries")])) == Self.numbers(3, 4))
    #expect(try Self.ids(ExpenseFilter(categories: [MoneyBook.uncategorised!])) == Self.numbers(8), "a category the vault does not know counts as uncategorized")
  }

  @Test func shouldCompareAnAmountOnlyWithExpensesInItsCurrency() throws {
    #expect(try Self.ids(ExpenseFilter(amount: ExpenseAmountBound(currency: F.gbp, comparison: .atLeast, minor: 2_000))) == Self.numbers(7, 3), "the bound is inclusive")
    #expect(try Self.ids(ExpenseFilter(amount: ExpenseAmountBound(currency: F.gbp, comparison: .atMost, minor: 2_000))) == Self.numbers(7))
    #expect(
      try Self.ids(ExpenseFilter(amount: ExpenseAmountBound(currency: F.eur, comparison: .atLeast, minor: 1_000))) == Self.numbers(1),
      "£300.00 is never compared with euros")
    #expect(try Self.ids(ExpenseFilter(amount: ExpenseAmountBound(currency: F.jpy, comparison: .atMost, minor: 1_000_000))).isEmpty)
  }

  @Test func shouldTellEachKindApartAndAdmitAnyOfSeveral() throws {
    #expect(try Self.ids(ExpenseFilter(kinds: [.oneTime])) == Self.numbers(1, 7, 3, 2, 8, 4, 6))
    #expect(try Self.ids(ExpenseFilter(kinds: [.subscriptionCharge])) == Self.numbers(5))
    #expect(try Self.ids(ExpenseFilter(kinds: [.refunded])) == Self.numbers(4), "from the refund records, never from the amount")
    #expect(try Self.ids(ExpenseFilter(kinds: [.fromSavings])) == Self.numbers(6))
    #expect(try Self.ids(ExpenseFilter(kinds: [.withReceipt])) == Self.numbers(4))
    #expect(try Self.ids(ExpenseFilter(kinds: [.fromSavings, .subscriptionCharge])) == Self.numbers(5, 6))
  }

  @Test func shouldListOnlyWhatEveryDimensionAdmits() throws {
    let filter = ExpenseFilter(
      dates: .span(Self.november), currencies: [F.eur, F.gbp], budgets: [HomeBudget.id, Self.tripID], categories: [MoneyReadsFixture.category("food")],
      amount: ExpenseAmountBound(currency: F.gbp, comparison: .atLeast, minor: 1_000), kinds: [.oneTime])
    #expect(try Self.ids(filter) == Self.numbers(7))
    #expect(!filter.narrowsOnlyByDate)
    var wider = filter
    wider.amount = nil
    #expect(try Self.ids(wider) == Self.numbers(1, 7))
    #expect(try Self.ids(wider, search: "lunch") == Self.numbers(1), "the search narrows the filtered set")
  }

  @Test func shouldSearchNotesAndMerchantsTrimmedInAnyCase() throws {
    #expect(try Self.ids(ExpenseFilter(), search: "  CAFÉ ") == Self.numbers(1))
    #expect(try Self.ids(ExpenseFilter(), search: "train") == Self.numbers(3))
    #expect(try Self.ids(ExpenseFilter(), search: "shopping").isEmpty, "a category's name is not searched")
  }

  @Test func shouldSortOldestFirstAndLargestWithinEachCurrency() throws {
    #expect(try Self.ids(ExpenseFilter(), sort: .oldest) == Self.numbers(6, 4, 8, 5, 2, 3, 7, 1))
    let largest = try Self.listing(sort: .largest)
    #expect(largest.summary.currencies.map(\.currency.code) == ["GBP", "USD", "EUR"], "£320.00 is €368.00, $50.00 is €45.00, then €36.99")
    #expect(largest.rows.items.map(\.expense.id) == Self.numbers(3, 7, 2, 1, 5, 4, 6, 8))
    #expect(largest.sections.map(\.key) == [.currency(F.gbp), .currency(F.usd), .currency(F.eur)])
    #expect(largest.sections.first?.totals.map(\.totalMinor) == [32_000])
  }

  @Test func shouldOrderTheCurrenciesByCodeWhileOneWaitsForARate() throws {
    let (book, budgets) = Self.books(rates: [MoneyReadsFixture.rate("USD", "EUR", on: "2026-11-19", "0.9")])
    let listing = try ExpenseListing.make(book, budgets: budgets, query: ExpenseQuery(sort: .largest))
    #expect(listing.summary.currencies.map(\.currency.code) == ["EUR", "GBP", "USD"])
    #expect(listing.rows.items.first?.expense.id == MoneyReadsFixture.id(1))
  }

  @Test func shouldGroupThePageByDayWithEachWholeDaysTotalsPerCurrency() throws {
    let all = try Self.listing()
    #expect(all.sections.map(\.key) == ["2026-11-20", "2026-11-19", "2026-11-05", "2026-11-03", "2026-11-02", "2026-10-15"].map { .day(MoneyReadsFixture.date($0)) })
    let nineteenth = try #require(all.sections.first { $0.key == .day(MoneyReadsFixture.date("2026-11-19")) })
    #expect(nineteenth.rows.map(\.expense.id) == Self.numbers(7, 3, 2))
    #expect(nineteenth.totals.map(\.currency.code) == ["GBP", "USD"])
    #expect(nineteenth.totals.map(\.totalMinor) == [32_000, 5_000])
    #expect(nineteenth.totals.map(\.count) == [2, 1])

    let first = try Self.listing(page: try PageRequest(offset: 0, limit: 2))
    #expect(first.rows.items.map(\.expense.id) == Self.numbers(1, 7))
    #expect(first.sections.map(\.rows.count) == [1, 1])
    #expect(first.sections.last?.totals.map(\.totalMinor) == [32_000, 5_000], "a header totals its whole day, rows on later pages included")
    let second = try Self.listing(page: try PageRequest(offset: 2, limit: 2))
    #expect(second.sections.first?.key == .day(MoneyReadsFixture.date("2026-11-19")), "the day goes on under its header on the next page")
  }

  @Test func shouldSummariseTheWholeFilteredSetWithTheHomeTotalApart() throws {
    let summary = try Self.listing(ExpenseFilter(dates: .span(Self.november)), page: try PageRequest(offset: 0, limit: 1)).summary
    #expect(summary.count == 7, "the summary counts every match, not the page")
    #expect(summary.currencies.map(\.currency.code) == ["GBP", "USD", "EUR"])
    #expect(summary.currencies.map(\.totalMinor) == [32_000, 5_000, 3_299])
    #expect(summary.inHome?.totalMinor == Int64(36_800 + 4_500 + 3_299))
    #expect(summary.inHome?.pending == PendingConversions.none)

    let (book, budgets) = Self.books(rates: [])
    let waiting = try ExpenseListing.make(book, budgets: budgets, query: ExpenseQuery(filter: ExpenseFilter(dates: .span(Self.november))))
    #expect(waiting.summary.inHome?.totalMinor == 3_299)
    #expect(waiting.summary.inHome?.pending.awaitingRate == 3)
    #expect(waiting.summary.currencies.map(\.totalMinor) == [3_299, 32_000, 5_000], "own-currency totals need no rate")

    let empty = try Self.listing(ExpenseFilter(currencies: [F.jpy])).summary
    #expect(empty.count == 0 && empty.currencies.isEmpty && empty.inHome?.totalMinor == 0)
  }

  @Test func shouldSummariseNothingInHomeBeforeTheVaultHasSettings() throws {
    let book = MoneyBook(settings: nil, expenses: Self.expenses, rates: Self.rates)
    let listing = try ExpenseListing.make(book, budgets: F.book(expenses: Self.expenses), query: ExpenseQuery())
    #expect(listing.summary.count == 8)
    #expect(listing.summary.inHome == nil && listing.summary.currencies.isEmpty)
    #expect(listing.sections.allSatisfy { $0.totals.isEmpty })
  }

  @Test func shouldOfferTheCurrenciesCategoriesBudgetsAndMonthsThereAreExpensesFor() throws {
    let (book, budgets) = Self.books()
    let options = try #require(try ExpenseFilterOptions.make(book, budgets: budgets, today: F.today))
    #expect(options.currencies.map(\.code) == ["EUR", "GBP", "USD"], "home first, then by code")
    #expect(options.categories.map(\.key.key) == ["food", "groceries", "transport", "shopping", "subs", "uncat"], "in the categories' own order")
    #expect(options.budgets.map(\.id) == [HomeBudget.id, Self.tripID, Self.dollarsID])
    #expect(options.trips.map(\.id) == [Self.tripID])
    #expect(options.months.map(\.start) == [MoneyReadsFixture.date("2026-11-01"), MoneyReadsFixture.date("2026-10-01")], "newest first, back to the earliest expense")

    let foreign = MoneyBook(settings: MoneyReadsFixture.settings(), expenses: [Self.expense(1, 100, F.usd, on: "2026-11-02")], rates: [])
    let only = try #require(try ExpenseFilterOptions.make(foreign, budgets: F.book(), today: F.today))
    #expect(only.currencies == [F.usd], "home only once something was spent in it")
    #expect(only.months.count == 1)
  }
}
