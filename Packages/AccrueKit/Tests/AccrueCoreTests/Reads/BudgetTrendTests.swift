import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Budget trend", TestTimeLimit.quick)
struct BudgetTrendTests {
  private typealias F = BudgetStandingsFixture

  private static let september = MoneyReadsFixture.date("2026-09-01")
  private static let october = MoneyReadsFixture.date("2026-10-01")

  private static func trend(_ book: BudgetBook, budget: UUID? = nil) throws -> BudgetTrend {
    try #require(try BudgetTrend.make(book, budget: budget, today: F.today))
  }

  private static func month(_ trend: BudgetTrend, _ start: String) throws -> BudgetTrendMonth {
    try #require(trend.months.first { $0.period.start == MoneyReadsFixture.date(start) })
  }

  @Test func shouldReadAClosedMonthFromItsSnapshotAndTheCurrentOneAsItStands() throws {
    let key = PeriodCloseKey(budget: MoneyReadsFixture.mainID, periodStart: Self.october)
    let close = PeriodClose(
      depositedMinor: 0, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-11-04"), spentMinor: 70_000, limitMinor: 90_000, medianExpenseMinor: nil)
    let book = F.book(
      budgets: [F.main(createdOn: "2026-09-01")],
      expenses: [F.expense(1, 20_000, on: "2026-10-05"), F.expense(2, 12_000, on: "2026-11-03"), F.expense(3, 2_000, on: "2026-11-21", fromSavingsMinor: 500)],
      closes: [key: close])
    let trend = try Self.trend(book)

    let october = try Self.month(trend, "2026-10-01")
    #expect(october.state == .ended(isClosed: true))
    #expect(october.spentMinor == 70_000 && october.limitMinor == 90_000, "the close froze what it judged, whatever the expenses say now")
    let november = try #require(trend.months.last)
    #expect(november.spentMinor == 13_500, "the part drawn on savings is left out, as the standing counts it")
    #expect(november.limitMinor == 100_000)
  }

  @Test func shouldMeasureAMonthWithATripAgainstTheReducedLimit() throws {
    var budget = F.monthly(2, F.gbp, limitMinor: 800_000, createdOn: "2026-09-01")
    budget.reducesForTrips = true
    let trip = F.trip(3, F.usd, limitMinor: 50_000, from: "2026-10-01", through: "2026-10-16")
    let trend = try Self.trend(F.book(budgets: [F.main(), budget, trip], expenses: [F.expense(1, 1_000, F.gbp, on: "2026-10-20")]), budget: budget.id)

    #expect(trend.budget.id == budget.id)
    #expect(trend.months.map(\.period.start) == [Self.september, Self.october, MoneyReadsFixture.date("2026-11-01")], "from the month it was created in")
    let october = try Self.month(trend, "2026-10-01")
    #expect(october.limitMinor == 387_097, "15 of 31 days at home")
    #expect(october.limit?.isReduced == true && october.limit?.fullMinor == 800_000)
    #expect(october.spentMinor == 1_000)
    #expect(try Self.month(trend, "2026-09-01").limit?.isReduced == false)
  }

  @Test func shouldListTheTripsThatStartedWithinTheMonthsNewestFirst() throws {
    let old = F.trip(3, F.usd, limitMinor: 50_000, from: "2025-10-01", through: "2025-10-10")
    let spanning = F.trip(4, F.usd, limitMinor: 50_000, from: "2025-11-28", through: "2025-12-03")
    let summer = F.trip(5, F.gbp, limitMinor: 80_000, from: "2026-07-01", through: "2026-07-14")
    let upcoming = F.trip(6, F.usd, limitMinor: 50_000, from: "2026-12-01", through: "2026-12-05")
    let running = F.trip(7, F.usd, limitMinor: 50_000, from: "2026-11-20", through: "2026-11-24")
    let book = F.book(budgets: [F.main(), old, spanning, summer, upcoming, running], expenses: [F.expense(1, 30_000, F.gbp, on: "2026-07-03")])
    let trips = try Self.trend(book).trips

    #expect(trips.map(\.id) == [running.id, summer.id, spanning.id], "a trip ending in the first month counts; one not started does not")
    let shown = try #require(trips.first { $0.id == summer.id })
    #expect(shown.spend.spentMinor == 30_000 && shown.limitMinor == 80_000, "in the trip's own currency")
  }

  @Test func shouldShowUpToTwelveMonthsEndingWithTheMonthHoldingToday() throws {
    let trend = try Self.trend(F.book(budgets: [F.main(createdOn: "2025-01-01")], expenses: [F.expense(1, 4_000, on: "2026-06-10")]))
    #expect(trend.budget.id == MoneyReadsFixture.mainID)
    #expect(trend.months.count == BudgetTrend.monthCount)
    #expect(trend.months.first?.period.start == MoneyReadsFixture.date("2025-12-01"))
    #expect(trend.months.last?.period.start == MoneyReadsFixture.date("2026-11-01") && trend.months.last?.state == .current)
    #expect(try Self.month(trend, "2026-06-01").spentMinor == 4_000)
    let empty = try Self.month(trend, "2026-07-01")
    #expect(empty.spentMinor == 0 && empty.limitMinor == 100_000, "a month with no spending is a zero bar against its limit")
    #expect(empty.state == .ended(isClosed: false))
  }

  @Test func shouldShowTheMonthsBeforeTheBudgetFromItsFirstExpenseOn() throws {
    let imported = [F.expense(1, 4_000, on: "2026-08-10", loggedOn: "2026-11-20"), F.expense(2, 700, on: "2026-10-02", loggedOn: "2026-11-20")]
    let trend = try Self.trend(F.book(expenses: imported))
    #expect(trend.months.map(\.period.start.month) == [8, 9, 10, 11], "created in November, imported back to August")
    #expect(trend.months.map(\.spentMinor) == [4_000, 0, 700, 0], "a month imported long after its grace still shows what was spent")
    #expect(try Self.trend(F.book()).months.map(\.period.start.month) == [11])
  }

  @Test func shouldOfferTheMonthlyBudgetsAndFallBackToTheFirst() throws {
    let pounds = F.monthly(2, F.gbp, limitMinor: 800_000)
    let trip = F.trip(3, F.usd, limitMinor: 50_000, from: "2026-11-10", through: "2026-11-12")
    let book = F.book(budgets: [F.main(createdOn: "2026-10-01"), pounds, trip])
    #expect(try Self.trend(book).monthlyBudgets.map(\.id) == [MoneyReadsFixture.mainID, pounds.id], "trips are not monthly budgets")
    #expect(try Self.trend(book, budget: trip.id).budget.id == MoneyReadsFixture.mainID, "a trip has no months, so the first monthly budget stands in")
    #expect(try Self.trend(book, budget: F.id(99)).budget.id == MoneyReadsFixture.mainID, "nor does a budget that is gone")
    #expect(try BudgetTrend.make(F.book(budgets: [trip]), budget: nil, today: F.today) == nil)
  }

  @Test func shouldKeepExpensesLoggedAfterTheGraceOutOfAMonthThatHadItsOwn() throws {
    let expenses = [
      F.expense(1, 1_000, on: "2026-10-10"), F.expense(2, 5_000, on: "2026-10-12", loggedOn: "2026-11-20"),
      F.expense(3, 300, on: "2026-09-12", loggedOn: "2026-11-20"),
    ]
    let trend = try Self.trend(F.book(budgets: [F.main(createdOn: "2026-09-01")], expenses: expenses))
    #expect(try Self.month(trend, "2026-10-01").spentMinor == 1_000, "what its close will judge")
    #expect(try Self.month(trend, "2026-09-01").spentMinor == 300, "nothing was logged in time, so the month shows what came late")
  }
}
