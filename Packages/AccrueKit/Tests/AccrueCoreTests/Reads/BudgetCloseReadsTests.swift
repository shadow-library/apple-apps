import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Budget close reads", TestTimeLimit.quick)
struct BudgetCloseReadsTests {
  private typealias F = BudgetStandingsFixture

  private static let october = MoneyReadsFixture.date("2026-10-01")
  /// The main budget from July, spending 50 000, 60 000 and 70 000 in July, August and September: October's typical month is 60 000.
  private static let history = [
    F.expense(101, 50_000, on: "2026-07-10"), F.expense(102, 60_000, on: "2026-08-10"), F.expense(103, 70_000, on: "2026-09-10"),
  ]

  /// One expense in October, so the main budget's October has spending to judge.
  private static let spending = history + [F.expense(100, 1_000, on: "2026-10-03")]

  private static func millis(_ date: String, hour: Int = 0) -> Int64 {
    MoneyReadsFixture.millis(MoneyReadsFixture.date(date), hour: hour)
  }

  private static func book(
    budgets: [BudgetRecord] = [F.main(createdOn: "2026-07-01")], removed: [BudgetRecord] = [], expenses: [ExpenseRecord] = spending,
    closes: [PeriodCloseKey: PeriodClose] = [:], timeZone: String? = nil
  ) -> BudgetBook {
    var settings = AccountSettingsRecord()
    settings.timeZone = timeZone
    return F.book(budgets: budgets, removed: removed, expenses: expenses, closes: closes, settings: settings)
  }

  private static func closable(_ book: BudgetBook, today: LocalDate = F.today, now: Int64 = millis("2026-11-21", hour: 12)) -> [ClosablePeriod] {
    BudgetCloseReads.closable(book, at: EditMoment(instantMillis: now, today: today))
  }

  private static func october(_ book: BudgetBook, budget: UUID = MoneyReadsFixture.mainID, now: Int64 = millis("2026-11-21", hour: 12)) -> ClosablePeriod? {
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
    let main = try #require(book.budgets.live.first)
    let period = try #require(main.period(containing: Self.october))

    #expect(book.earliestCloseMillis(of: period) == earliest, "midnight in Berlin after the three grace days, an hour before UTC's")
    #expect(book.logged(main, in: period).cutoffMillis == earliest, "one moment for both")
    #expect(Self.october(book, now: earliest - 1) == nil)
    let closable = try #require(Self.october(book, now: earliest))
    #expect(closable.spentMinor == 1_000, "logged an hour before the moment counts; at it, not")
    #expect(closable.judged == EditMoment(instantMillis: earliest, today: F.today))
  }

  @Test func shouldCloseTheMonthsStartingOnOrAfterTheDayTheBudgetWasCreatedOldestFirst() {
    let starts = { (book: BudgetBook) in Self.closable(book).map(\.period.start.isoString) }
    #expect(starts(Self.book()) == ["2026-07-01", "2026-08-01", "2026-09-01", "2026-10-01"])
    #expect(starts(Self.book(budgets: [F.main(createdOn: "2026-09-02")])) == ["2026-10-01"], "created mid-September")
    #expect(starts(Self.book(budgets: [F.main(createdOn: "2026-10-01")])) == ["2026-10-01"], "created on October's first day")
    #expect(starts(Self.book(budgets: [F.main(createdOn: "2026-10-02")])).isEmpty)
    let grace = Self.closable(Self.book(), today: MoneyReadsFixture.date("2026-11-03"), now: Self.millis("2026-11-03", hour: 23))
    #expect(grace.allSatisfy { $0.period.start < Self.october }, "October's grace is not over")
  }

  @Test func shouldCloseOnlyLiveBudgetsWithALimitThatHaveNotClosed() {
    let usd = F.monthly(1, F.usd, limitMinor: 50_000, createdOn: "2026-10-01")
    let unlimited = F.monthly(2, F.gbp, limitMinor: nil, createdOn: "2026-07-01")
    let removed = F.monthly(3, F.jpy, limitMinor: 50_000, createdOn: "2026-07-01")
    let dollars = [F.expense(200, 1_000, F.usd, on: "2026-10-04"), F.expense(201, 1_000, F.gbp, on: "2026-10-04"), F.expense(202, 1_000, F.jpy, on: "2026-10-04")]
    let book = Self.book(budgets: [F.main(createdOn: "2026-09-30"), usd, unlimited], removed: [removed], expenses: Self.spending + dollars)
    #expect(Self.closable(book).map(\.budget.id) == [MoneyReadsFixture.mainID, usd.id])

    let closed = Self.book(
      budgets: [F.main(createdOn: "2026-09-30"), usd], expenses: Self.spending + dollars,
      closes: [PeriodCloseKey(budget: MoneyReadsFixture.mainID, periodStart: Self.october): Self.close()])
    #expect(Self.closable(closed).map(\.budget.id) == [usd.id])
    #expect(Self.closable(Self.book(budgets: [F.main(limitMinor: nil, createdOn: "2026-07-01")])).isEmpty, "a budget without a limit")
    #expect(Self.closable(Self.book(budgets: [])).isEmpty)
  }

  @Test func shouldOrderClosesByPeriodThenByBudget() {
    let usd = F.monthly(1, F.usd, limitMinor: 50_000, createdOn: "2026-09-01")
    let dollars = [F.expense(200, 1_000, F.usd, on: "2026-09-04"), F.expense(201, 1_000, F.usd, on: "2026-10-04")]
    let closes = Self.closable(Self.book(budgets: [usd, F.main(createdOn: "2026-08-31")], expenses: Self.spending + dollars))
    #expect(closes.map(\.key.budget) == [MoneyReadsFixture.mainID, usd.id, MoneyReadsFixture.mainID, usd.id])
    #expect(closes.map(\.period.start.month) == [9, 9, 10, 10])
  }

  @Test func shouldNeverCloseAPeriodWithoutAnExpenseCounted() {
    let usd = F.monthly(1, F.usd, limitMinor: 50_000, createdOn: "2026-07-01")
    let trip = BudgetRecord(
      id: F.id(7), name: "Trip", currency: F.eur, limitMinor: 50_000,
      period: .trip(from: MoneyReadsFixture.date("2026-10-10"), through: MoneyReadsFixture.date("2026-10-20")), createdOn: MoneyReadsFixture.date("2026-10-09"))
    let budgets = [F.main(createdOn: "2026-10-01"), usd, trip]
    let quiet = Self.book(budgets: budgets, expenses: Self.spending)
    #expect(Self.closable(quiet).map(\.budget.id) == [MoneyReadsFixture.mainID], "a month without dollars and a trip without spending are not judged")

    let uncounted = Self.book(
      budgets: budgets,
      expenses: Self.history + [F.expense(1, 2_000, F.gbp, on: "2026-10-03", budget: usd.id), F.expense(2, 3_000, MoneyReadsFixture.currency("ZZZ"), on: "2026-10-12")])
    #expect(
      Self.closable(uncounted).isEmpty, "neither pounds sent to the dollar budget nor an unknown currency inside the trip count in a budget")
  }

  @Test func shouldNeverCloseAMonthWithoutAnExpenseNorPutItsBudgetIntoSavings() throws {
    let book = Self.book(expenses: Self.history)
    #expect(Self.october(book) == nil)
    #expect(Self.october(book, now: Self.millis("2027-06-01")) == nil, "however long it waits")
    let state = BudgetCloseReads.state(book, today: F.today)
    #expect(state.awaiting[MoneyReadsFixture.mainID]?.map(\.start.month) == [7, 8, 9], "nothing waits on an empty October")
    let refunded = Self.book(expenses: Self.history + [F.expense(1, 0, on: "2026-10-05"), F.expense(2, 9_000, on: "2026-10-06", fromSavingsMinor: 9_000)])
    #expect(Self.october(refunded) == nil, "neither an expense refunded in full nor one paid whole from savings is counted")
  }

  @Test func shouldJudgeAPeriodOverOnlyAboveItsLimit() throws {
    let outcome = { (spent: Int64) in Self.october(Self.book(expenses: Self.history + [F.expense(1, spent, on: "2026-10-05")]))?.outcome }
    #expect(outcome(100_000) == .within)
    #expect(outcome(100_001) == .over)
    let zero = Self.book(budgets: [F.main(limitMinor: 0, createdOn: "2026-07-01")])
    #expect(Self.october(zero)?.outcome == .over, "anything over a zero limit")
  }

  @Test func shouldDepositNothingUntilTwoMonthsAreComplete() throws {
    let calibrating = try #require(Self.october(Self.book(budgets: [F.main(createdOn: "2026-09-01")])))
    #expect(calibrating.outcome == .within && calibrating.deposit == .skipped(.calibrating))
    #expect(Self.october(Self.book(budgets: [F.main(createdOn: "2026-08-01")]))?.deposit == .amount(70_500), "the typical 65 000 times 1.1 less 1 000")
  }

  @Test func shouldLeaveTheSavingsPartOutOfWhatAMonthSpent() throws {
    let drew = try #require(Self.october(Self.book(expenses: Self.history + [F.expense(1, 70_000, on: "2026-10-05", fromSavingsMinor: 30_000)])))
    #expect(drew.spentMinor == 40_000 && drew.deposit == .amount(26_000))
  }

  @Test func shouldDepositTheReferenceLessSpendingInAMonthWithinItsLimit() throws {
    let deposit = { (spent: Int64, budgets: [BudgetRecord]) in
      Self.october(Self.book(budgets: budgets, expenses: Self.history + [F.expense(1, spent, on: "2026-10-05")]))?.deposit
    }
    let main = [F.main(createdOn: "2026-07-01")]
    #expect(deposit(50_000, main) == .amount(16_000), "the typical month times 1.1, 66 000, under the limit")
    #expect(deposit(66_000, main) == .skipped(.reachedReference))
    #expect(deposit(90_000, main) == .skipped(.reachedReference), "within the limit, over the reference")
    #expect(deposit(120_000, main) == .skipped(.over))
    #expect(deposit(10_000, [F.main(limitMinor: 62_000, createdOn: "2026-07-01")]) == .amount(52_000), "the limit caps the reference")

    let closable = try #require(Self.october(Self.book(expenses: Self.history + [F.expense(1, 50_000, on: "2026-10-05")])))
    #expect(
      closable.close
        == PeriodClose(depositedMinor: 16_000, currency: F.eur, closedOn: F.today, spentMinor: 50_000, limitMinor: 100_000, medianExpenseMinor: 50_000))
  }

  @Test func shouldCloseATripOnceWithinOrOverWithoutADeposit() throws {
    let trip = BudgetRecord(
      id: F.id(7), name: "Trip", currency: F.eur, limitMinor: 50_000,
      period: .trip(from: MoneyReadsFixture.date("2026-10-10"), through: MoneyReadsFixture.date("2026-10-20")), createdOn: MoneyReadsFixture.date("2026-10-12"))
    let within = Self.book(budgets: [F.main(createdOn: "2026-07-01"), trip], expenses: [F.expense(1, 100, on: "2026-10-11")])
    #expect(Self.closable(within, now: Self.millis("2026-10-24") - 1).isEmpty)
    let closes = Self.closable(within, today: MoneyReadsFixture.date("2026-10-24"), now: Self.millis("2026-10-24"))
    let closed = try #require(closes.first { $0.budget.id == trip.id })
    #expect(closed.outcome == .within && closed.deposit == .skipped(.trip))

    let over = Self.book(budgets: [F.main(createdOn: "2026-07-01"), trip], expenses: [F.expense(1, 55_000, on: "2026-10-11")])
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
    let main = try #require(book.budgets.live.first)
    let november = try #require(main.period(containing: F.today))
    let logged = try #require(book.history(of: main, before: november, today: F.today)?.months.last)
    let closable = try #require(Self.october(book))
    #expect(closable.spentMinor == logged.spentMinor && closable.spentMinor == 14_000)
    #expect(closable.limitMinor == logged.limitMinor && closable.medianExpenseMinor == logged.medianExpenseMinor && logged.medianExpenseMinor == 5_000)

    let frozen = Self.book(expenses: book.assignments.expenses, closes: [closable.key: closable.close])
    let read = try #require(frozen.history(of: main, before: november, today: F.today)?.months.last)
    #expect(read.source == .close(closable.close))
    #expect(read.spentMinor == logged.spentMinor && read.limitMinor == logged.limitMinor && read.medianExpenseMinor == logged.medianExpenseMinor)
  }

  @Test func shouldTellWhichPeriodsWaitForTheirCloseAndWhichHaveClosed() throws {
    var main = F.main(createdOn: "2026-09-01")
    main.reducesForTrips = true
    let trip = BudgetRecord(
      id: F.id(7), name: "Trip", currency: F.usd, limitMinor: 50_000,
      period: .trip(from: MoneyReadsFixture.date("2026-10-10"), through: MoneyReadsFixture.date("2026-10-20")), createdOn: MoneyReadsFixture.date("2026-10-09"))
    let september = PeriodCloseKey(budget: MoneyReadsFixture.mainID, periodStart: MoneyReadsFixture.date("2026-09-01"))
    let state = BudgetCloseReads.state(Self.book(budgets: [main, trip], closes: [september: Self.close()]), today: MoneyReadsFixture.date("2026-11-01"))
    let october = BudgetPeriod(span: try #require(DateSpan.month(of: Self.october)))
    #expect(state.awaiting == [MoneyReadsFixture.mainID: [october]], "October waits from its last day, before its grace is over; the trip has no expense")
    #expect(state.awaitingTripDays == [Self.october: 11])
    #expect(state.closed == [september] && state.closedMonths == [september.periodStart])
    #expect(state.closedReducedMonths == [september.periodStart] && state.awaitingReducedMonths == [Self.october])
  }

  @Test func shouldDepositInTheBudgetsOwnCurrency() throws {
    let usd = F.monthly(1, F.usd, limitMinor: 100_000, createdOn: "2026-07-01")
    let expenses = [
      F.expense(101, 50_000, F.usd, on: "2026-07-10"), F.expense(102, 60_000, F.usd, on: "2026-08-10"), F.expense(103, 70_000, F.usd, on: "2026-09-10"),
      F.expense(1, 50_001, F.usd, on: "2026-10-05"), F.expense(2, 90_000, on: "2026-10-05"),
    ]
    let closable = try #require(Self.october(Self.book(budgets: [F.main(createdOn: "2026-07-01"), usd], expenses: expenses), budget: usd.id))
    #expect(closable.spentMinor == 50_001 && closable.deposit == .amount(15_999), "66,000 less the dollars spent, whatever the euros did")
    #expect(closable.close.currency == F.usd && closable.close.depositedMinor == 15_999)
  }
}
