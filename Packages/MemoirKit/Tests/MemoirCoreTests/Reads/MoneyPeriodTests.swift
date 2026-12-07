import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Money periods", TestTimeLimit.standard)
struct MoneyPeriodTests {
  private typealias F = BudgetStandingsFixture

  private static let october = DateSpan(start: MoneyReadsFixture.date("2026-10-01"), end: MoneyReadsFixture.date("2026-10-31"))!

  private static func span(_ start: String, _ end: String) -> DateSpan? {
    DateSpan(start: MoneyReadsFixture.date(start), end: MoneyReadsFixture.date(end))
  }

  private static func expense(_ number: Int, _ amountMinor: Int64, _ currency: String = "EUR", on date: String, category: String = "food") -> ExpenseRecord {
    MoneyReadsFixture.expense(number, amountMinor, currency, on: date, category: category)
  }

  private static func period(
    _ expenses: [ExpenseRecord], rates: [FxRateRecord] = [], range: FinanceRange = .month, anchor: String? = nil, today: LocalDate = F.today
  ) throws -> MoneyPeriod {
    let book = MoneyBook(settings: MoneyReadsFixture.settings(), expenses: expenses, rates: rates)
    let budgets = F.book(expenses: expenses, rates: rates)
    return try #require(try MoneyPeriod.make(book, budgets: budgets, range: range, anchor: anchor.map(MoneyReadsFixture.date), today: today))
  }

  @Test func shouldStepWeeksMonthsAndYearsAcrossTheirBoundaries() {
    let newYear = MoneyReadsFixture.date("2026-01-01")
    #expect(FinanceRange.week.period(-1, from: newYear) == Self.span("2025-12-22", "2025-12-28"), "the week holding New Year starts in December")
    #expect(FinanceRange.week.period(1, from: newYear) == Self.span("2026-01-05", "2026-01-11"))
    #expect(FinanceRange.week.period(0, from: newYear) == Self.span("2025-12-29", "2026-01-04"))
    #expect(FinanceRange.month.period(-1, from: newYear) == Self.span("2025-12-01", "2025-12-31"))
    #expect(FinanceRange.month.period(-1, from: MoneyReadsFixture.date("2026-03-31")) == Self.span("2026-02-01", "2026-02-28"), "a longer month steps whole")
    #expect(FinanceRange.month.period(1, from: MoneyReadsFixture.date("2025-12-15")) == Self.span("2026-01-01", "2026-01-31"))
    #expect(FinanceRange.year.period(-1, from: MoneyReadsFixture.date("2028-02-29")) == Self.span("2027-01-01", "2027-12-31"))
    #expect(FinanceRange.year.period(2, from: MoneyReadsFixture.date("2026-06-01")) == Self.span("2028-01-01", "2028-12-31"))
  }

  @Test func shouldBrowseBackToTheEarliestExpenseAndForwardToToday() throws {
    let expenses = [Self.expense(1, 1000, on: "2026-09-10"), Self.expense(2, 500, on: "2026-11-20")]

    let november = try Self.period(expenses)
    #expect(november.isCurrent && november.period == Self.span("2026-11-01", "2026-11-30"))
    #expect(november.previousAnchor == MoneyReadsFixture.date("2026-10-31"))
    #expect(november.nextAnchor == nil, "forward stops at the period holding today")

    let october = try Self.period(expenses, anchor: "2026-10-31")
    #expect(!october.isCurrent && october.period == Self.october)
    #expect(october.previousAnchor == MoneyReadsFixture.date("2026-09-30"))
    #expect(october.nextAnchor == F.today, "the period holding today is anchored on today")

    let september = try Self.period(expenses, anchor: "2026-09-30")
    #expect(september.previousAnchor == nil, "back stops at the period holding the earliest expense")
    #expect(september.nextAnchor == MoneyReadsFixture.date("2026-10-31"))

    #expect(try Self.period(expenses, anchor: "2027-01-05").period == november.period, "an anchor after today reads the period holding today")
    #expect(try Self.period(expenses, range: .week).previousAnchor == MoneyReadsFixture.date("2026-11-15"))
    #expect(try Self.period(expenses, range: .year).previousAnchor == nil, "every expense falls in this year")
    #expect(try Self.period([]).previousAnchor == nil, "nothing to browse back to without an expense")
  }

  @Test func shouldCompareAPastPeriodWholeWithTheWholePeriodBefore() throws {
    let expenses = [
      Self.expense(1, 1000, on: "2026-10-05"), Self.expense(2, 2000, on: "2026-10-28"), Self.expense(3, 1500, on: "2026-09-25"), Self.expense(4, 500, on: "2026-11-20"),
    ]

    let october = try Self.period(expenses, anchor: "2026-10-31").spend
    #expect(!october.isCurrent)
    #expect(october.spent.totalMinor == 3000)
    #expect(october.spentSoFarMinor == 3000, "a past period is compared in whole")
    #expect(october.comparison == Self.span("2026-09-01", "2026-09-30"))
    #expect(october.previousMinor == 1500)
    #expect(october.delta == Fraction(numerator: 1500, denominator: 1500))

    let november = try Self.period(expenses).spend
    #expect(november.isCurrent)
    #expect(november.comparison == Self.span("2026-10-01", "2026-10-21"), "the current period keeps the same days of the one before")
    #expect(november.previousMinor == 1000)

    let week = try Self.period(expenses, range: .week, anchor: "2026-10-28").spend
    #expect(week.comparison == Self.span("2026-10-19", "2026-10-25"))
    #expect(week.delta == nil, "nothing the week before")
  }

  @Test func shouldTotalEachCurrencyLargestFirstInHomeOnlyWhenEveryOneConverts() throws {
    let rates = [MoneyReadsFixture.rate("USD", "EUR", on: "2026-11-10", "0.9"), MoneyReadsFixture.rate("GBP", "EUR", on: "2026-11-11", "1.15")]
    let converted = [Self.expense(1, 1000, on: "2026-11-09"), Self.expense(2, 5000, "USD", on: "2026-11-10"), Self.expense(3, 2000, "GBP", on: "2026-11-11")]

    let currencies = try Self.period(converted, rates: rates).spend.currencies
    #expect(currencies.map(\.currency.code) == ["USD", "GBP", "EUR"], "€45.00, €23.00, then €10.00")
    #expect(currencies.map(\.totalMinor) == [5000, 2000, 1000], "each total exactly as spent")

    let pending = try Self.period(converted + [Self.expense(4, 1000, "JPY", on: "2026-11-12")], rates: rates).spend.currencies
    #expect(pending.map(\.currency.code) == ["EUR", "GBP", "JPY", "USD"], "one waiting for a rate orders them by code")
    #expect(pending.first { $0.currency.code == "JPY" }?.home.pending.awaitingRate == 1)
  }

  @Test func shouldBreakEachCurrencyDownByCategoryAsSpent() throws {
    let expenses = [
      Self.expense(1, 1000, on: "2026-11-09"), Self.expense(2, 300, on: "2026-11-10", category: "transport"),
      Self.expense(3, 5000, "USD", on: "2026-11-10", category: "shopping"), Self.expense(4, 700, "USD", on: "2026-11-11"),
      Self.expense(5, 900, "JPY", on: "2026-11-11"),
    ]
    let spend = try Self.period(expenses).spend

    #expect(spend.breakdowns.map(\.currency.code) == spend.currencies.map(\.currency.code))
    let dollars = try #require(spend.breakdowns.first { $0.currency.code == "USD" })
    #expect(dollars.categories.map(\.category.key) == ["shopping", "food"])
    #expect(dollars.categories.map(\.totalMinor) == [5000, 700], "no rate is needed to add one currency up")
    #expect(dollars.categories.map(\.percentOfLargest) == [100, 14])
    #expect(dollars.categories.allSatisfy { $0.pending == .none })
    let euros = try #require(spend.breakdowns.first { $0.currency.code == "EUR" })
    #expect(euros.categories.map(\.category.key) == ["food", "transport"])
    #expect(euros.categories.map(\.count) == [1, 1])
    #expect(spend.breakdowns.first { $0.currency.code == "JPY" }?.categories.map(\.totalMinor) == [900])
  }

  @Test func shouldReadTheBudgetsOfAPastMonthFromTheirCloseOrTheirLoggedExpenses() throws {
    var home = F.home(createdOn: "2026-09-01")
    home.reducesForTrips = true
    let usd = F.monthly(4, F.usd, limitMinor: 50_000, createdOn: "2026-09-15")
    let later = F.monthly(2, F.gbp, limitMinor: 10_000, createdOn: "2026-11-01")
    let budgets = [
      home, usd, later, F.trip(3, F.eur, limitMinor: 30_000, from: "2026-10-01", through: "2026-10-10"),
      F.trip(5, F.eur, limitMinor: 30_000, from: "2026-11-05", through: "2026-11-08"),
    ]
    let expenses = [F.expense(1, 40_000, on: "2026-10-20"), F.expense(2, 60_000, F.usd, on: "2026-10-12")]
    let key = MoneyCloseKey(budget: HomeBudget.id, periodStart: Self.october.start)
    let deposit = { (limit: Int64) in
      SavingsDeposit(
        amountMinor: 0, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-11-04"), command: MoneyReadsFixture.id(900), spentMinor: 40_000, limitMinor: limit,
        medianExpenseMinor: nil)
    }
    let closedAt = [key: MoneyReadsFixture.millis(MoneyReadsFixture.date("2026-11-04"), hour: 1)]
    let month = { (book: BudgetBook) throws -> BudgetMonth in
      guard case .month(let month) = try PeriodBudgets.make(book, range: .month, period: Self.october, today: F.today) else {
        throw MemoirFixtureError(description: "October has ended")
      }
      return month
    }

    let october = try month(F.book(budgets: budgets, expenses: expenses, closes: closedAt, deposits: [key: deposit(67_742)]))
    #expect(october.monthly.map(\.id) == [HomeBudget.id, usd.id], "a monthly budget created after the month is left out")
    #expect(october.trips.map(\.id) == [F.id(3)], "only the trips overlapping the month")
    #expect(october.trips.first?.phase == .ended)

    let closed = try #require(october.monthly.first)
    #expect(closed.state == .closed)
    #expect(closed.month.spentMinor == 40_000 && closed.month.limitMinor == 67_742, "100,000 × 21 ÷ 31, as the close froze it")
    #expect(closed.limit?.tripDays == 10, "the reduction still gives the frozen limit, so it is said")
    #expect(closed.leftMinor == 27_742)

    let open = try #require(october.monthly.last)
    #expect(open.state == .notClosed)
    #expect(open.month.spentMinor == 60_000 && open.month.limitMinor == 50_000)
    #expect(open.leftMinor == -10_000)
    #expect(open.limit?.isReduced == false)

    let rewritten = try month(F.book(budgets: budgets, expenses: expenses, closes: closedAt, deposits: [key: deposit(100_000)]))
    #expect(rewritten.monthly.first?.month.limitMinor == 100_000)
    #expect(rewritten.monthly.first?.limit == nil, "a reduction that no longer gives the frozen limit is not said")

    let paused = HeroPauseRecord(from: MoneyReadsFixture.date("2026-10-15"), through: MoneyReadsFixture.date("2026-10-16"))
    let unjudged = try month(F.book(budgets: budgets, expenses: expenses, heroPauses: [paused]))
    #expect(unjudged.monthly.map(\.state) == [.notJudged, .notJudged])
  }

  @Test func shouldShowTheBudgetsOfTheMonthHoldingAWeeksLastDayAndNoneForAPastYear() throws {
    let book = F.book()
    let lastOfOctober = try PeriodBudgets.make(book, range: .week, period: #require(Self.span("2026-10-19", "2026-10-25")), today: F.today)
    guard case .month(let month) = lastOfOctober else { throw MemoirFixtureError(description: "the week ends in October") }
    #expect(month.period.span == Self.october)
    #expect(month.monthly.map(\.id) == [HomeBudget.id], "Home stands in every month")

    let intoNovember = try PeriodBudgets.make(book, range: .week, period: #require(Self.span("2026-10-26", "2026-11-01")), today: F.today)
    #expect(intoNovember == .current(try F.standings(book)), "a week ending this month shows the budgets as they stand")
    #expect(try PeriodBudgets.make(book, range: .month, period: #require(Self.span("2026-11-01", "2026-11-30")), today: F.today) == .current(try F.standings(book)))
    #expect(try PeriodBudgets.make(book, range: .year, period: #require(Self.span("2026-01-01", "2026-12-31")), today: F.today) == .current(try F.standings(book)))
    #expect(try PeriodBudgets.make(book, range: .year, period: #require(Self.span("2025-01-01", "2025-12-31")), today: F.today) == .pastYear)
  }

  @Test func shouldReadAPeriodFromTheStore() async throws {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(
      stores.main, [MoneyReadsFixture.settings(budgetMinor: 20_000), Self.expense(1, 1200, on: "2026-10-20"), Self.expense(2, 800, on: "2026-11-02")])
    let october = try #require(try await MoneyReads.period(in: stores, range: .month, anchor: MoneyReadsFixture.date("2026-10-31"), today: F.today))
    #expect(october.period == Self.october)
    #expect(october.spend.currencies.map(\.totalMinor) == [1200])
    guard case .month(let month) = october.budgets else { throw MemoirFixtureError(description: "October has ended") }
    #expect(month.monthly.first?.month.spentMinor == 1200)
    let streamed = try await MoneyReadsFixture.first(MoneyReads.observePeriod(in: stores, range: .month, anchor: nil, today: F.today))
    #expect(streamed?.isCurrent == true)
  }
}

@Suite("Expense defaults", TestTimeLimit.quick)
struct ExpenseDefaultsTests {
  private static let inr = MoneyReadsFixture.currency("INR")
  private static let aed = MoneyReadsFixture.currency("AED")
  private static let usd = MoneyReadsFixture.currency("USD")
  private static let offered = [inr, aed, usd]
  private static let day = MoneyReadsFixture.date("2026-12-08")

  private static func budgets(_ records: [BudgetRecord] = [], removed: [BudgetRecord] = []) -> Budgets {
    let listing = MemoirListing(
      entries: records.map { MemoirEntry(record: $0, isRemoved: false) } + removed.map { MemoirEntry(record: $0, isRemoved: true) }, unreadable: 0)
    return Budgets(listing, settings: MoneyReadsFixture.settings(home: "INR"))
  }

  private static func spent(_ number: Int, _ currency: CurrencyCode, on date: String, cycle: Bool = false) -> ExpenseRecord {
    var expense = MoneyReadsFixture.expense(number, 100, currency.code, on: date)
    if cycle {
      expense.cycle = ExpenseCycleSeed(
        subscription: MoneyReadsFixture.id(800), amountMinor: 100, occurredOn: MoneyReadsFixture.date(date), category: MoneyReadsFixture.category("subs"))
    }
    return expense
  }

  private static func defaults(_ budgets: Budgets = budgets(), _ expenses: [ExpenseRecord] = []) -> ExpenseDefaults {
    ExpenseDefaults(home: inr, budgets: budgets, expenses: expenses)
  }

  private static func trip(_ currency: CurrencyCode, from: String, through: String) -> BudgetRecord {
    BudgetRecord(
      id: MoneyReadsFixture.id(70), name: "Trip", currency: currency, limitMinor: 1000,
      period: .trip(from: MoneyReadsFixture.date(from), through: MoneyReadsFixture.date(through)), createdOn: MoneyReadsFixture.date("2026-12-01"))
  }

  @Test func shouldTakeTheCurrencyOfATripCoveringTheDate() {
    let defaults = Self.defaults(Self.budgets([Self.trip(Self.usd, from: "2026-12-05", through: "2026-12-10")]), [Self.spent(1, Self.aed, on: "2026-12-07")])
    #expect(defaults.currency(on: Self.day, offered: Self.offered) == Self.usd, "the trip comes before the recent expenses")
    #expect(defaults.currency(on: MoneyReadsFixture.date("2026-12-11"), offered: Self.offered) == Self.aed, "a day after the trip")
    #expect(defaults.currency(on: Self.day, offered: [Self.inr, Self.aed]) == Self.inr, "a trip currency not offered gives home")
    let deleted = Self.defaults(Self.budgets(removed: [Self.trip(Self.usd, from: "2026-12-05", through: "2026-12-10")]))
    #expect(deleted.currency(on: Self.day, offered: Self.offered) == Self.inr, "a deleted trip counts for nothing")
  }

  @Test func shouldTakeTheCurrencyMostUsedInTheThirtyDaysUpToTheDate() {
    let expenses = [
      Self.spent(1, Self.aed, on: "2026-12-01"), Self.spent(2, Self.aed, on: "2026-11-15"), Self.spent(3, Self.aed, on: "2026-11-09"),
      Self.spent(4, Self.inr, on: "2026-12-02"), Self.spent(5, Self.inr, on: "2026-12-03"),
      Self.spent(6, Self.inr, on: "2026-11-08"), Self.spent(7, Self.inr, on: "2026-12-09"),
    ]
    #expect(Self.defaults(Self.budgets(), expenses).currency(on: Self.day, offered: Self.offered) == Self.aed, "three dirhams to two rupees within the window")

    let subscriptions = (10..<15).map { Self.spent($0, Self.inr, on: "2026-12-05", cycle: true) }
    #expect(Self.defaults(Self.budgets(), expenses + subscriptions).currency(on: Self.day, offered: Self.offered) == Self.aed, "subscription charges are left out")
    #expect(Self.defaults(Self.budgets(), expenses).currency(on: Self.day, offered: [Self.inr, Self.usd]) == Self.inr, "a currency not offered gives home")
  }

  @Test func shouldBreakTiesTowardHomeThenByCode() {
    let homeTie = [Self.spent(1, Self.aed, on: "2026-12-01"), Self.spent(2, Self.inr, on: "2026-12-02")]
    #expect(Self.defaults(Self.budgets(), homeTie).currency(on: Self.day, offered: Self.offered) == Self.inr)
    let foreignTie = [Self.spent(1, Self.usd, on: "2026-12-01"), Self.spent(2, Self.aed, on: "2026-12-02")]
    #expect(Self.defaults(Self.budgets(), foreignTie).currency(on: Self.day, offered: Self.offered) == Self.aed)
  }

  @Test func shouldFallBackToHomeWithNothingRecent() {
    #expect(Self.defaults().currency(on: Self.day, offered: Self.offered) == Self.inr)
    let old = [Self.spent(1, Self.aed, on: "2026-10-01")]
    #expect(Self.defaults(Self.budgets(), old).currency(on: Self.day, offered: Self.offered) == Self.inr)
  }
}
