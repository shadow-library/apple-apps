import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Budget close reads", TestTimeLimit.quick)
struct BudgetCloseReadsTests {
  private typealias F = BudgetStandingsFixture

  private static let october = MoneyReadsFixture.date("2026-10-01")
  /// Home from July, spending 50 000, 60 000 and 70 000 in July, August and September: October's typical month is 60 000.
  private static let history = [
    F.expense(101, 50_000, on: "2026-07-10"), F.expense(102, 60_000, on: "2026-08-10"), F.expense(103, 70_000, on: "2026-09-10"),
  ]

  /// One expense in October, so Home's October has spending to judge.
  private static let spending = history + [F.expense(100, 1_000, on: "2026-10-03")]

  private static func millis(_ date: String, hour: Int = 0) -> Int64 {
    MoneyReadsFixture.millis(MoneyReadsFixture.date(date), hour: hour)
  }

  private static func book(
    budgets: [BudgetRecord] = [F.home(createdOn: "2026-07-01")], removed: [BudgetRecord] = [], expenses: [ExpenseRecord] = spending, rates: [FxRateRecord] = [],
    closes: [PeriodCloseKey: PeriodClose] = [:], timeZone: String? = nil
  ) -> BudgetBook {
    var settings = MoneyReadsFixture.settings()
    settings.timeZone = timeZone
    return F.book(budgets: budgets, removed: removed, expenses: expenses, rates: rates, closes: closes, settings: settings)
  }

  private static func closable(_ book: BudgetBook, today: LocalDate = F.today, now: Int64 = millis("2026-11-21", hour: 12)) -> [ClosablePeriod] {
    BudgetCloseReads.closable(book, at: EditMoment(instantMillis: now, today: today))
  }

  private static func october(_ book: BudgetBook, budget: UUID = HomeBudget.id, now: Int64 = millis("2026-11-21", hour: 12)) -> ClosablePeriod? {
    closable(book, now: now).first { $0.key == PeriodCloseKey(budget: budget, periodStart: october) }
  }

  private static func close(depositedMinor: Int64 = 0, spentMinor: Int64 = 1_000) -> PeriodClose {
    PeriodClose(
      depositedMinor: depositedMinor, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-11-05"), spentMinor: spentMinor, limitMinor: 100_000,
      medianExpenseMinor: 1_000)
  }

  @Test func shouldOpenAPeriodAtTheSameMomentItsHistoryStopsCountingNewExpensesInTheAccountsZone() throws {
    let earliest = Self.millis("2026-11-03", hour: 23)
    let book = Self.book(
      expenses: Self.history + [
        F.expense(1, 1_000, on: "2026-10-31", loggedOn: "2026-11-03", hour: 22), F.expense(2, 4_000, on: "2026-10-31", loggedOn: "2026-11-03", hour: 23),
      ], timeZone: "Europe/Berlin")
    let home = try #require(book.liveBudgets(today: F.today).first)
    let period = try #require(home.period(containing: Self.october))

    #expect(book.earliestCloseMillis(of: period) == earliest, "midnight in Berlin after the three grace days, an hour before UTC's")
    #expect(book.logged(home, in: period, converter: try #require(book.converter)).cutoffMillis == earliest, "one moment for both")
    #expect(Self.october(book, now: earliest - 1) == nil)
    let closable = try #require(Self.october(book, now: earliest))
    #expect(closable.spentMinor == 1_000, "logged an hour before the moment counts; at it, not")
    #expect(closable.judged == EditMoment(instantMillis: earliest, today: F.today))
  }

  @Test func shouldHoldAPeriodWhileAnExpenseWaitsForARateThenCloseWithoutIt() throws {
    let book = Self.book(expenses: Self.history + [F.expense(1, 20_000, on: "2026-10-05"), F.expense(2, 3_000, F.usd, on: "2026-10-06")])
    let earliest = Self.millis("2026-11-04")
    let held = Self.millis("2026-11-11")
    #expect(Self.october(book, now: earliest) == nil)
    #expect(Self.october(book, now: held - 1) == nil)
    let closable = try #require(Self.october(book, now: held), "seven days after the earliest moment")
    #expect(closable.spentMinor == 20_000)
    #expect(closable.excluded.awaitingRate == 1 && closable.excluded.currencies == [F.usd])

    let rated = Self.book(
      expenses: Self.history + [F.expense(1, 20_000, on: "2026-10-05"), F.expense(2, 3_000, F.usd, on: "2026-10-06")],
      rates: [MoneyReadsFixture.rate("USD", "EUR", on: "2026-10-06", "0.5")])
    #expect(Self.october(rated, now: earliest)?.spentMinor == 21_500, "the rate arrived: no hold")
  }

  @Test func shouldNeverHoldAPeriodForAnExpenseThatCannotConvert() throws {
    let book = Self.book(expenses: Self.history + [F.expense(1, 20_000, on: "2026-10-05"), F.expense(2, 3_000, MoneyReadsFixture.currency("ZZZ"), on: "2026-10-06")])
    let closable = try #require(Self.october(book, now: Self.millis("2026-11-04")))
    #expect(closable.spentMinor == 20_000 && closable.excluded.unconvertible == 1 && closable.excluded.awaitingRate == 0)
  }

  @Test func shouldCloseTheMonthsStartingOnOrAfterTheDayTheBudgetWasCreatedOldestFirst() {
    let starts = { (book: BudgetBook) in Self.closable(book).map(\.period.start.isoString) }
    #expect(starts(Self.book()) == ["2026-07-01", "2026-08-01", "2026-09-01", "2026-10-01"])
    #expect(starts(Self.book(budgets: [F.home(createdOn: "2026-09-02")])) == ["2026-10-01"], "created mid-September")
    #expect(starts(Self.book(budgets: [F.home(createdOn: "2026-10-01")])) == ["2026-10-01"], "created on October's first day")
    #expect(starts(Self.book(budgets: [F.home(createdOn: "2026-10-02")])).isEmpty)
    let grace = Self.closable(Self.book(), today: MoneyReadsFixture.date("2026-11-03"), now: Self.millis("2026-11-03", hour: 23))
    #expect(grace.allSatisfy { $0.period.start < Self.october }, "October's grace is not over")
  }

  @Test func shouldCloseOnlyLiveBudgetsWithALimitThatHaveNotClosed() {
    let usd = F.monthly(1, F.usd, limitMinor: 50_000, createdOn: "2026-10-01")
    let unlimited = F.monthly(2, F.gbp, limitMinor: nil, createdOn: "2026-07-01")
    let removed = F.monthly(3, F.jpy, limitMinor: 50_000, createdOn: "2026-07-01")
    let dollars = [F.expense(200, 1_000, F.usd, on: "2026-10-04")]
    let book = Self.book(budgets: [F.home(createdOn: "2026-10-01"), usd, unlimited], removed: [removed], expenses: Self.spending + dollars)
    #expect(Self.closable(book).map(\.budget.id) == [HomeBudget.id, usd.id])

    let closed = Self.book(
      budgets: [F.home(createdOn: "2026-10-01"), usd], expenses: Self.spending + dollars,
      closes: [PeriodCloseKey(budget: HomeBudget.id, periodStart: Self.october): Self.close()])
    #expect(Self.closable(closed).map(\.budget.id) == [usd.id])
    #expect(Self.closable(Self.book(budgets: [F.home(limitMinor: nil, createdOn: "2026-07-01")])).isEmpty, "Home without a limit")
    #expect(Self.closable(Self.book(budgets: [])).isEmpty, "Home not written yet stands in from today")
  }

  @Test func shouldOrderClosesByPeriodThenByBudget() {
    let usd = F.monthly(1, F.usd, limitMinor: 50_000, createdOn: "2026-09-01")
    let dollars = [F.expense(200, 1_000, F.usd, on: "2026-09-04"), F.expense(201, 1_000, F.usd, on: "2026-10-04")]
    let closes = Self.closable(Self.book(budgets: [usd, F.home(createdOn: "2026-09-01")], expenses: Self.spending + dollars))
    #expect(closes.map(\.key.budget) == [HomeBudget.id, usd.id, HomeBudget.id, usd.id])
    #expect(closes.map(\.period.start.month) == [9, 9, 10, 10])
  }

  @Test func shouldNeverCloseAPeriodWithoutAnExpenseCounted() {
    let usd = F.monthly(1, F.usd, limitMinor: 50_000, createdOn: "2026-07-01")
    let trip = BudgetRecord(
      id: F.id(7), name: "Trip", currency: F.eur, limitMinor: 50_000,
      period: .trip(from: MoneyReadsFixture.date("2026-10-10"), through: MoneyReadsFixture.date("2026-10-20")), createdOn: MoneyReadsFixture.date("2026-10-09"))
    let budgets = [F.home(createdOn: "2026-10-01"), usd, trip]
    let quiet = Self.book(budgets: budgets, expenses: Self.spending)
    #expect(Self.closable(quiet).map(\.budget.id) == [HomeBudget.id], "a month without dollars and a trip without spending are not judged")

    let excluded = Self.book(
      budgets: budgets,
      expenses: Self.history + [F.expense(1, 2_000, F.gbp, on: "2026-10-03", budget: usd.id), F.expense(2, 3_000, MoneyReadsFixture.currency("ZZZ"), on: "2026-10-12")])
    #expect(
      Self.closable(excluded, now: Self.millis("2026-11-11")).isEmpty,
      "the dollar budget's pounds still wait for a rate after the hold, the trip's expense never converts and Home had nothing logged")
  }

  @Test func shouldNeverCloseAHomeMonthWithoutAnExpenseNorPutItsBudgetIntoSavings() throws {
    let book = Self.book(expenses: Self.history)
    #expect(Self.october(book) == nil)
    #expect(Self.october(book, now: Self.millis("2027-06-01")) == nil, "however long it waits")
    let state = BudgetCloseReads.state(book, today: F.today)
    #expect(state.awaiting[HomeBudget.id]?.map(\.start.month) == [7, 8, 9], "nothing waits on an empty October")
    let refunded = Self.book(expenses: Self.history + [F.expense(1, 0, on: "2026-10-05"), F.expense(2, 9_000, on: "2026-10-06", fromSavingsMinor: 9_000)])
    #expect(Self.october(refunded) == nil, "neither an expense refunded in full nor one paid whole from savings is counted")
  }

  @Test func shouldJudgeAPeriodOverOnlyAboveItsLimit() throws {
    let outcome = { (spent: Int64) in Self.october(Self.book(expenses: Self.history + [F.expense(1, spent, on: "2026-10-05")]))?.outcome }
    #expect(outcome(100_000) == .within)
    #expect(outcome(100_001) == .over)
    let zero = Self.book(budgets: [F.home(limitMinor: 0, createdOn: "2026-07-01")])
    #expect(Self.october(zero)?.outcome == .over, "anything over a zero limit")
  }

  @Test func shouldDepositNothingUntilTwoMonthsAreComplete() throws {
    let calibrating = try #require(Self.october(Self.book(budgets: [F.home(createdOn: "2026-09-01")])))
    #expect(calibrating.outcome == .within && calibrating.deposit == .skipped(.calibrating))
    #expect(Self.october(Self.book(budgets: [F.home(createdOn: "2026-08-01")]))?.deposit == .amount(70_500, rate: nil), "the typical 65 000 times 1.1 less 1 000")
  }

  @Test func shouldLeaveTheSavingsPartOutOfWhatAMonthSpent() throws {
    let drew = try #require(Self.october(Self.book(expenses: Self.history + [F.expense(1, 70_000, on: "2026-10-05", fromSavingsMinor: 30_000)])))
    #expect(drew.spentMinor == 40_000 && drew.deposit == .amount(26_000, rate: nil))
  }

  @Test func shouldDepositTheReferenceLessSpendingInAMonthWithinItsLimit() throws {
    let deposit = { (spent: Int64, budgets: [BudgetRecord]) in
      Self.october(Self.book(budgets: budgets, expenses: Self.history + [F.expense(1, spent, on: "2026-10-05")]))?.deposit
    }
    let home = [F.home(createdOn: "2026-07-01")]
    #expect(deposit(50_000, home) == .amount(16_000, rate: nil), "the typical month times 1.1, 66 000, under the limit")
    #expect(deposit(66_000, home) == .skipped(.reachedReference))
    #expect(deposit(90_000, home) == .skipped(.reachedReference), "within the limit, over the reference")
    #expect(deposit(120_000, home) == .skipped(.over))
    #expect(deposit(10_000, [F.home(limitMinor: 62_000, createdOn: "2026-07-01")]) == .amount(52_000, rate: nil), "the limit caps the reference")

    let closable = try #require(Self.october(Self.book(expenses: Self.history + [F.expense(1, 50_000, on: "2026-10-05")])))
    #expect(
      closable.close
        == PeriodClose(depositedMinor: 16_000, currency: F.eur, closedOn: F.today, spentMinor: 50_000, limitMinor: 100_000, medianExpenseMinor: 50_000))
  }

  @Test func shouldConvertAForeignBudgetsDepositAtItsNewestRateOnOrBeforeTheCloseDay() throws {
    let usd = F.monthly(1, F.usd, limitMinor: 100_000, createdOn: "2026-07-01")
    let expenses = [
      F.expense(101, 50_000, F.usd, on: "2026-07-10"), F.expense(102, 60_000, F.usd, on: "2026-08-10"), F.expense(103, 70_000, F.usd, on: "2026-09-10"),
      F.expense(1, 50_001, F.usd, on: "2026-10-05"),
    ]
    let rates = [
      MoneyReadsFixture.rate("USD", "EUR", on: "2026-11-01", "0.5"), MoneyReadsFixture.rate("USD", "EUR", on: "2026-11-20", "0.9"),
      MoneyReadsFixture.rate("USD", "EUR", on: "2026-11-22", "2"),
    ]
    let closable = try #require(Self.october(Self.book(budgets: [F.home(createdOn: "2026-07-01"), usd], expenses: expenses, rates: rates), budget: usd.id))
    #expect(closable.deposit == .amount(14_399, rate: MoneyReadsFixture.decimal("0.9")), "15 999 dollar cents at 0.9, halves up")
    #expect(closable.close.rate == MoneyReadsFixture.decimal("0.9") && closable.close.currency == F.eur)
  }

  @Test func shouldHoldAForeignDepositWithoutARateThenDepositNothing() throws {
    let usd = F.monthly(1, F.usd, limitMinor: 100_000, createdOn: "2026-07-01")
    let expenses = [
      F.expense(101, 50_000, F.usd, on: "2026-07-10"), F.expense(102, 60_000, F.usd, on: "2026-08-10"), F.expense(103, 70_000, F.usd, on: "2026-09-10"),
      F.expense(1, 10_000, F.usd, on: "2026-10-05"),
    ]
    let book = Self.book(budgets: [F.home(createdOn: "2026-07-01"), usd], expenses: expenses)
    #expect(Self.october(book, budget: usd.id, now: Self.millis("2026-11-10", hour: 12)) == nil)
    let closable = try #require(Self.october(book, budget: usd.id, now: Self.millis("2026-11-11")))
    #expect(closable.deposit == .skipped(.rateMissing) && closable.outcome == .within)
    #expect(closable.close.depositedMinor == 0 && closable.close.rate == nil)
  }

  @Test func shouldCloseATripOnceWithinOrOverWithoutADeposit() throws {
    let trip = BudgetRecord(
      id: F.id(7), name: "Trip", currency: F.eur, limitMinor: 50_000,
      period: .trip(from: MoneyReadsFixture.date("2026-10-10"), through: MoneyReadsFixture.date("2026-10-20")), createdOn: MoneyReadsFixture.date("2026-10-12"))
    let within = Self.book(budgets: [F.home(createdOn: "2026-07-01"), trip], expenses: [F.expense(1, 100, on: "2026-10-11")])
    #expect(Self.closable(within, now: Self.millis("2026-10-24") - 1).isEmpty)
    let closes = Self.closable(within, today: MoneyReadsFixture.date("2026-10-24"), now: Self.millis("2026-10-24"))
    let closed = try #require(closes.first { $0.budget.id == trip.id })
    #expect(closed.outcome == .within && closed.deposit == .skipped(.trip))

    let over = Self.book(budgets: [F.home(createdOn: "2026-07-01"), trip], expenses: [F.expense(1, 55_000, on: "2026-10-11")])
    #expect(Self.closable(over).first { $0.budget.id == trip.id }?.outcome == .over)

    var late = trip
    late.createdOn = MoneyReadsFixture.date("2026-10-14")
    #expect(!Self.closable(Self.book(budgets: [late], expenses: [F.expense(1, 100, on: "2026-10-11")])).contains { $0.budget.id == trip.id }, "more than three days backdated")
  }

  @Test func shouldFreezeTheSameSpendingLimitAndMedianTheHistoryReadsForTheLoggedMonth() throws {
    let book = Self.book(
      expenses: Self.history + [
        F.expense(1, 3_000, on: "2026-10-02"), F.expense(2, 5_000, on: "2026-10-12"), F.expense(3, 8_000, on: "2026-10-20", fromSavingsMinor: 2_000),
        F.expense(4, 9_000, on: "2026-10-31", loggedOn: "2026-11-05"),
      ])
    let home = try #require(book.liveBudgets(today: F.today).first)
    let november = try #require(home.period(containing: F.today))
    let logged = try #require(book.history(of: home, before: november, today: F.today)?.months.last)
    let closable = try #require(Self.october(book))
    #expect(closable.spentMinor == logged.spentMinor && closable.spentMinor == 14_000)
    #expect(closable.limitMinor == logged.limitMinor && closable.medianExpenseMinor == logged.medianExpenseMinor && logged.medianExpenseMinor == 5_000)

    let frozen = Self.book(expenses: book.assignments.expenses, closes: [closable.key: closable.close])
    let read = try #require(frozen.history(of: home, before: november, today: F.today)?.months.last)
    #expect(read.source == .close(closable.close))
    #expect(read.spentMinor == logged.spentMinor && read.limitMinor == logged.limitMinor && read.medianExpenseMinor == logged.medianExpenseMinor)
  }

  @Test func shouldTellWhichPeriodsWaitForTheirCloseAndWhichHaveClosed() throws {
    var home = F.home(createdOn: "2026-09-01")
    home.reducesForTrips = true
    let trip = BudgetRecord(
      id: F.id(7), name: "Trip", currency: F.usd, limitMinor: 50_000,
      period: .trip(from: MoneyReadsFixture.date("2026-10-10"), through: MoneyReadsFixture.date("2026-10-20")), createdOn: MoneyReadsFixture.date("2026-10-09"))
    let september = PeriodCloseKey(budget: HomeBudget.id, periodStart: MoneyReadsFixture.date("2026-09-01"))
    let state = BudgetCloseReads.state(Self.book(budgets: [home, trip], closes: [september: Self.close()]), today: MoneyReadsFixture.date("2026-11-01"))
    let october = BudgetPeriod(span: try #require(DateSpan.month(of: Self.october)))
    #expect(state.awaiting == [HomeBudget.id: [october]], "October waits from its last day, before its grace is over; the trip has no expense")
    #expect(state.awaitingTripDays == [Self.october: 11])
    #expect(state.closed == [september] && state.closedMonths == [september.periodStart])
    #expect(state.closedReducedMonths == [september.periodStart] && state.awaitingReducedMonths == [Self.october])
  }
}
