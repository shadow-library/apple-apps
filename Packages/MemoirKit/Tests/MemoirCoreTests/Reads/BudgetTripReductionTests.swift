import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Budget trip reduction", TestTimeLimit.quick)
struct BudgetTripReductionTests {
  private typealias F = BudgetStandingsFixture

  private static let dirhams = 2
  private static let october = MoneyReadsFixture.date("2026-10-01")

  private static func reducing(_ record: BudgetRecord) -> BudgetRecord {
    var record = record
    record.reducesForTrips = true
    return record
  }

  private static func dirhamBudget(reduces: Bool = true) -> BudgetRecord {
    let record = F.monthly(dirhams, F.gbp, limitMinor: 800_000)
    return reduces ? reducing(record) : record
  }

  private static func standing(_ book: BudgetBook, today: String = "2026-11-21") throws -> BudgetPeriodStanding {
    try #require(try F.standings(book, today: MoneyReadsFixture.date(today)).standing(of: F.id(dirhams)))
  }

  @Test func shouldMeasureAMonthWithoutTripsAgainstItsFullLimit() throws {
    let standing = try Self.standing(F.book(budgets: [F.home(), Self.dirhamBudget()]))
    #expect(standing.limit == BudgetLimit(fullMinor: 800_000, tripDays: 0, days: 30))
    #expect(standing.limitMinor == 800_000)
    #expect(standing.limit?.isReduced == false)
  }

  @Test func shouldShrinkTheLimitByTheShareOfTheMonthOnATripInAnyCurrency() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-11-05", through: "2026-11-25")
    let book = F.book(budgets: [F.home(), Self.dirhamBudget(), trip], expenses: [F.expense(1, 100_000, F.gbp, on: "2026-11-02")])
    let standing = try Self.standing(book)

    #expect(standing.limit == BudgetLimit(fullMinor: 800_000, tripDays: 21, days: 30))
    #expect(standing.limitMinor == 240_000, "800,000 × 9 ÷ 30")
    #expect(standing.leftMinor == 140_000)
    #expect(standing.projectedMinor == 225_000, "100,000 over the 4 days at home so far, carried over the 9")
    #expect(standing.pace == .onTrack)
    #expect(standing.safePerDayMinor == 28_000, "140,000 over the 5 days at home left, today included")
  }

  @Test func shouldCountOnlyTheDaysOfATripSpanningTwoMonthsThatFallInThePeriod() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-10-25", through: "2026-11-04")
    let book = F.book(budgets: [F.home(), Self.dirhamBudget(), trip])

    let november = try Self.standing(book)
    #expect(november.limit?.tripDays == 4)
    #expect(november.limitMinor == 693_333, "800,000 × 26 ÷ 30 = 693,333.3")

    let october = try Self.standing(book, today: "2026-10-28")
    #expect(october.limit?.tripDays == 7)
    #expect(october.limitMinor == 619_355, "800,000 × 24 ÷ 31 = 619,354.8, halves up")
  }

  @Test func shouldCountADayTwoTripsShareOnce() throws {
    let first = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-11-05", through: "2026-11-15")
    let second = F.trip(4, F.usd, limitMinor: 50_000, from: "2026-11-10", through: "2026-11-20")
    let deleted = F.trip(5, F.usd, limitMinor: 50_000, from: "2026-11-25", through: "2026-11-30")
    let book = F.book(budgets: [F.home(), Self.dirhamBudget(), first, second], removed: [deleted])

    #expect(try Self.standing(book).limit?.tripDays == 16, "the 5th to the 20th; a deleted trip counts for nothing")
    #expect(try Self.standing(book).limitMinor == 373_333)
  }

  @Test func shouldKeepTheFullLimitWhileTheBudgetDoesNotReduceForTrips() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-11-05", through: "2026-11-25")
    let standing = try Self.standing(F.book(budgets: [F.home(), Self.dirhamBudget(reduces: false), trip]))
    #expect(standing.limit == BudgetLimit(fullMinor: 800_000, tripDays: 0, days: 30))
    #expect(standing.limitMinor == 800_000)
  }

  @Test func shouldReduceHomeAndNeverATrip() throws {
    let trip = F.trip(3, F.gbp, limitMinor: 50_000, from: "2026-11-01", through: "2026-11-10")
    let book = F.book(budgets: [Self.reducing(F.home()), Self.reducing(trip)])
    let standings = try F.standings(book)

    #expect(standings.homeBudget?.limitMinor == 66_667, "100,000 × 20 ÷ 30, halves up")
    #expect(standings.homeBudget?.limit?.tripDays == 10)
    #expect(standings.standing(of: trip.id)?.limitMinor == 50_000, "a trip's own limit is never reduced")
  }

  @Test func shouldRoundTheReducedLimitHalfUp() {
    #expect(BudgetLimit(fullMinor: 15, tripDays: 1, days: 2).minor == 8)
    #expect(BudgetLimit(fullMinor: 15, tripDays: 2, days: 2).minor == 0, "a month spent wholly away has nothing to spend at home")
  }

  @Test func shouldSpreadNothingOverAMonthSpentWhollyAway() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-11-01", through: "2026-11-30")
    let standing = try Self.standing(F.book(budgets: [F.home(), Self.dirhamBudget(), trip], expenses: [F.expense(1, 1_000, F.gbp, on: "2026-11-02")]))
    #expect(standing.limitMinor == 0)
    #expect(standing.projectedMinor == nil && standing.safePerDayMinor == nil)
    #expect(standing.pace == .over(byMinor: 1_000))
  }

  @Test func shouldAddUpTheReducedLimitInTheConsolidatedView() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-11-05", through: "2026-11-25")
    let standings = try F.standings(F.book(budgets: [F.home(), Self.reducing(F.monthly(Self.dirhams, F.eur, limitMinor: 300_000)), trip]))
    #expect(standings.consolidated.limitMinor == 240_000, "Home 100,000, the reduced 300,000 × 9 ÷ 30 and the trip 50,000")
  }

  @Test func shouldReadAnUnclosedMonthsHistoryAgainstItsReducedLimit() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-10-01", through: "2026-10-16")
    var budget = Self.dirhamBudget()
    budget.createdOn = MoneyReadsFixture.date("2026-09-01")
    let history = try #require(try Self.standing(F.book(budgets: [F.home(), budget, trip])).history)
    #expect(history.months.map(\.limitMinor) == [800_000, 387_097], "September, then October with 15 of 31 days at home")
  }

  @Test func shouldKeepAClosedMonthsRecordedLimit() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-10-01", through: "2026-10-16")
    var budget = Self.dirhamBudget()
    budget.createdOn = MoneyReadsFixture.date("2026-10-01")
    let key = MoneyCloseKey(budget: budget.id, periodStart: Self.october)
    let deposit = SavingsDeposit(
      amountMinor: 0, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-11-04"), command: MoneyReadsFixture.id(900), spentMinor: 1_000, limitMinor: 800_000,
      medianExpenseMinor: nil)
    var settings = MoneyReadsFixture.settings()
    settings.moneyScoredFrom = Self.october
    let book = F.book(
      budgets: [F.home(createdOn: "2026-10-01"), budget, trip], expenses: [F.expense(1, 1_000, F.gbp, on: "2026-10-20")],
      closes: [key: MoneyReadsFixture.millis(MoneyReadsFixture.date("2026-11-04"), hour: 1)], deposits: [key: deposit], settings: settings)

    let history = try #require(try Self.standing(book).history)
    #expect(history.months.map(\.limitMinor) == [800_000], "the deposit froze the limit the close judged, whatever the trips say now")
    #expect(!BudgetCloseReads.closable(book, today: F.today, nowMillis: .max).contains { $0.key == key }, "a closed month is never judged again")

    let arrived = F.book(
      budgets: [F.home(createdOn: "2026-10-01"), budget, trip], expenses: [F.expense(1, 1_000, F.gbp, on: "2026-10-20")], deposits: [key: deposit],
      settings: settings)
    let closable = try #require(BudgetCloseReads.closable(arrived, today: F.today, nowMillis: .max).first { $0.key == key })
    #expect(closable.limitMinor == 800_000, "a deposit record that arrived before its close keeps its limit")
  }

  @Test func shouldJudgeACloseAgainstTheReducedLimit() throws {
    let trip = F.trip(3, F.usd, limitMinor: 50_000, from: "2026-10-01", through: "2026-10-15")
    var settings = MoneyReadsFixture.settings()
    settings.moneyScoredFrom = Self.october
    let covered = (1...31).map { String(format: "2026-10-%02d", $0) }
    let history = [F.expense(101, 50_000, on: "2026-07-10"), F.expense(102, 60_000, on: "2026-08-10"), F.expense(103, 70_000, on: "2026-09-10")]
    let book = { (home: BudgetRecord) in
      F.book(budgets: [home, trip], expenses: history + [F.expense(1, 60_000, on: "2026-10-20")], covered: covered, settings: settings)
    }
    let october = { (book: BudgetBook) in
      BudgetCloseReads.closable(book, today: F.today, nowMillis: .max).first { $0.key == MoneyCloseKey(budget: HomeBudget.id, periodStart: Self.october) }
    }

    let reduced = try #require(october(book(Self.reducing(F.home(createdOn: "2026-07-01")))))
    #expect(reduced.limitMinor == 51_613, "100,000 × 16 ÷ 31 = 51,612.9, halves up")
    #expect(reduced.outcome == .over25, "60,000 is 16 percent over 51,613")
    #expect(reduced.deposit == .skipped(.overOrUnscored))
    #expect(reduced.snapshot(command: MoneyReadsFixture.id(900)).limitMinor == 51_613, "the deposit record freezes the reduced limit")

    let full = try #require(october(book(F.home(createdOn: "2026-07-01"))))
    #expect(full.limitMinor == 100_000)
    #expect(full.outcome == .withinTypical)

    let rent = Self.rent(2, 20_000, F.eur, on: "2026-10-01")
    let charged = F.book(
      budgets: [Self.reducing(F.home(createdOn: "2026-07-01")), trip], expenses: history + [F.expense(1, 60_000, on: "2026-10-20"), rent], covered: covered,
      settings: settings)
    #expect(try #require(october(charged)).limitMinor == 61_290, "the rent stays whole: 20,000 + 80,000 × 16 ÷ 31 = 61,290.3")
  }

  @Test func shouldReportTheTripDaysOfEveryMonthStillToCloseForAnEdit() throws {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-10-28", through: "2026-11-03")
    var settings = MoneyReadsFixture.settings()
    settings.moneyScoredFrom = Self.october
    let book = F.book(budgets: [F.home(createdOn: "2026-10-01"), trip], settings: settings)
    let state = BudgetCloseReads.state(book, today: MoneyReadsFixture.date("2026-11-02"), nowMillis: MoneyReadsFixture.millis(MoneyReadsFixture.date("2026-11-02")))
    #expect(state.awaiting[HomeBudget.id]?.map(\.start) == [Self.october])
    #expect(state.awaitingTripDays == [Self.october: 4])
  }
  private static func rent(_ number: Int, _ amountMinor: Int64, _ currency: CurrencyCode = F.gbp, on date: String, budget: UUID? = nil) -> ExpenseRecord {
    var expense = F.expense(number, amountMinor, currency, on: date, budget: budget)
    expense.cycle = ExpenseCycleSeed(
      subscription: MoneyReadsFixture.id(800 + number), amountMinor: amountMinor, occurredOn: MoneyReadsFixture.date(date), category: MoneyReadsFixture.category("home"))
    return expense
  }

  /// October: 31 days, 21 of them on a trip from the 5th to the 25th, 10 at home.
  private static func october(_ expenses: [ExpenseRecord]) throws -> BudgetPeriodStanding {
    let trip = F.trip(3, F.eur, limitMinor: 50_000, from: "2026-10-05", through: "2026-10-25")
    return try Self.standing(F.book(budgets: [F.home(), Self.dirhamBudget(), trip], expenses: expenses), today: "2026-10-28")
  }

  @Test func shouldKeepTheRentWholeAndProrateTheRestOfTheLimit() throws {
    let standing = try Self.october([Self.rent(1, 500_000, on: "2026-10-01"), F.expense(2, 40_000, F.gbp, on: "2026-10-02")])
    #expect(standing.limit == BudgetLimit(fullMinor: 800_000, fixedMinor: 500_000, tripDays: 21, days: 31))
    #expect(standing.limitMinor == 596_774, "500,000 + 300,000 × 10 ÷ 31 = 596,774.2")
    #expect(standing.spend.spentMinor == 540_000)
    #expect(standing.limit?.isReduced == true)
  }

  @Test func shouldLeaveTheFullLimitWhenTheChargesReachIt() throws {
    let standing = try Self.october([Self.rent(1, 900_000, on: "2026-10-01")])
    #expect(standing.limit?.fixedMinor == 800_000, "clamped to the full limit")
    #expect(standing.limitMinor == 800_000)
  }

  @Test func shouldMatchTheProratedLimitWithoutCharges() throws {
    let standing = try Self.october([F.expense(2, 40_000, F.gbp, on: "2026-10-02")])
    #expect(standing.limit?.fixedMinor == 0)
    #expect(standing.limitMinor == 258_065, "800,000 × 10 ÷ 31 = 258,064.5, halves up")
  }

  @Test func shouldKeepNothingWholeForAChargeStillWaitingForARate() throws {
    let standing = try Self.october([Self.rent(1, 500_000, F.usd, on: "2026-10-01", budget: F.id(Self.dirhams))])
    #expect(standing.spend.pending.awaitingRate == 1)
    #expect(standing.limit?.fixedMinor == 0 && standing.limitMinor == 258_065)
  }
}
