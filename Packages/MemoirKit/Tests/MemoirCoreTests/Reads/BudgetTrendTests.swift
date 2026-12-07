import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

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

  @Test func shouldShowTwelveMonthsOfHomeEndingWithTheMonthHoldingToday() throws {
    let trend = try Self.trend(F.book(budgets: [F.home(createdOn: "2026-11-01")], expenses: [F.expense(1, 4_000, on: "2026-06-10")]))
    #expect(trend.budget.isHome)
    #expect(trend.months.count == BudgetTrend.monthCount, "Home shows its months before it was written")
    #expect(trend.months.first?.period.start == MoneyReadsFixture.date("2025-12-01"))
    #expect(trend.months.last?.period.start == MoneyReadsFixture.date("2026-11-01"))
    #expect(trend.months.last?.state == .current)
    #expect(try Self.month(trend, "2026-06-01").spentMinor == 4_000)
    let empty = try Self.month(trend, "2026-07-01")
    #expect(empty.spentMinor == 0 && empty.limitMinor == 100_000, "a month with no spending is a zero bar against its limit")
    #expect(empty.state == .ended(.notClosed))
  }

  @Test func shouldReadAClosedMonthFromItsSnapshotAndTheCurrentOneAsItStands() throws {
    let key = MoneyCloseKey(budget: HomeBudget.id, periodStart: Self.october)
    let deposit = SavingsDeposit(
      amountMinor: 0, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-11-04"), command: MoneyReadsFixture.id(900), spentMinor: 70_000, limitMinor: 90_000,
      medianExpenseMinor: nil)
    let book = F.book(
      budgets: [F.home(createdOn: "2026-09-01")],
      expenses: [F.expense(1, 20_000, on: "2026-10-05"), F.expense(2, 12_000, on: "2026-11-03"), F.expense(3, 2_000, on: "2026-11-21", fromSavingsMinor: 500)],
      closes: [key: MoneyReadsFixture.millis(MoneyReadsFixture.date("2026-11-04"), hour: 1)], deposits: [key: deposit])
    let trend = try Self.trend(book)

    let october = try Self.month(trend, "2026-10-01")
    #expect(october.state == .ended(.closed))
    #expect(october.spentMinor == 70_000 && october.limitMinor == 90_000, "the close froze what it judged, whatever the expenses say now")
    #expect(october.pending == PendingConversions.none)
    let november = try #require(trend.months.last)
    #expect(november.spentMinor == 13_500, "the part drawn on savings is left out, as the standing counts it")
    #expect(november.limitMinor == 100_000)
  }

  @Test func shouldMeasureAMonthWithATripAgainstTheReducedLimit() throws {
    var budget = F.monthly(2, F.gbp, limitMinor: 800_000, createdOn: "2026-09-01")
    budget.reducesForTrips = true
    let trip = F.trip(3, F.usd, limitMinor: 50_000, from: "2026-10-01", through: "2026-10-16")
    let trend = try Self.trend(F.book(budgets: [F.home(), budget, trip], expenses: [F.expense(1, 1_000, F.gbp, on: "2026-10-20")]), budget: budget.id)

    #expect(trend.budget.id == budget.id)
    #expect(trend.months.map(\.period.start) == [Self.september, Self.october, MoneyReadsFixture.date("2026-11-01")], "from the month it was created in")
    let october = try Self.month(trend, "2026-10-01")
    #expect(october.limitMinor == 387_097, "15 of 31 days at home")
    #expect(october.limit?.isReduced == true && october.limit?.fullMinor == 800_000)
    #expect(october.spentMinor == 1_000)
    #expect(try Self.month(trend, "2026-09-01").limit?.isReduced == false)
  }

  @Test func shouldOfferTheMonthlyBudgetsHomeFirstAndFallBackToHome() throws {
    let pounds = F.monthly(2, F.gbp, limitMinor: 800_000)
    let trip = F.trip(3, F.usd, limitMinor: 50_000, from: "2026-11-10", through: "2026-11-12")
    let book = F.book(budgets: [F.home(), pounds, trip])
    #expect(try Self.trend(book).monthlyBudgets.map(\.id) == [HomeBudget.id, pounds.id], "trips are not monthly budgets")
    #expect(try Self.trend(book, budget: trip.id).budget.isHome, "a trip has no months, so Home stands in")
    #expect(try Self.trend(book, budget: F.id(99)).budget.isHome, "nor does a budget that is gone")
  }

  @Test func shouldListTheTripsThatStartedWithinTheMonthsNewestFirst() throws {
    let old = F.trip(3, F.usd, limitMinor: 50_000, from: "2025-10-01", through: "2025-10-10")
    let spanning = F.trip(4, F.usd, limitMinor: 50_000, from: "2025-11-28", through: "2025-12-03")
    let summer = F.trip(5, F.gbp, limitMinor: 80_000, from: "2026-07-01", through: "2026-07-14")
    let upcoming = F.trip(6, F.usd, limitMinor: 50_000, from: "2026-12-01", through: "2026-12-05")
    let running = F.trip(7, F.usd, limitMinor: 50_000, from: "2026-11-20", through: "2026-11-24")
    let book = F.book(budgets: [F.home(), old, spanning, summer, upcoming, running], expenses: [F.expense(1, 30_000, F.gbp, on: "2026-07-03")])
    let trips = try Self.trend(book).trips

    #expect(trips.map(\.id) == [running.id, summer.id, spanning.id], "a trip ending in the first month counts; one not started does not")
    let shown = try #require(trips.first { $0.id == summer.id })
    #expect(shown.spend.spentMinor == 30_000 && shown.limitMinor == 80_000, "in the trip's own currency")
  }
}
