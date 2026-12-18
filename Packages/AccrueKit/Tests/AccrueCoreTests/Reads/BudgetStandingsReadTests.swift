import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Budget standings reads", TestTimeLimit.standard)
struct BudgetStandingsReadTests {
  private typealias F = BudgetStandingsFixture

  private static func store() async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.settings(budgetMinor: 100_000)])
    return store
  }

  @Test func shouldEmitAgainAfterAnExpenseIsWritten() async throws {
    let store = try await Self.store()
    var standings = MoneyReads.observeBudgetStandings(in: store, today: F.today).makeAsyncIterator()
    let first = try #require(try await standings.next() ?? nil)
    #expect(first.homeBudget?.spend.spentMinor == 0)

    try await MoneyReadsFixture.seed(store, [F.expense(1, 1_500, on: "2026-11-04")])
    let second = try #require(try await standings.next() ?? nil)
    #expect(second.homeBudget?.spend.spentMinor == 1_500)
    #expect(second.homeBudget?.leftMinor == 98_500)
  }

  @Test func shouldReadAMonthAtItsGraceUntilItsCloseFreezesIt() async throws {
    let store = try await Self.store()
    try await MoneyReadsFixture.seed(
      store,
      [
        F.home(createdOn: "2026-09-01"), F.expense(1, 1_000, on: "2026-10-10"), F.expense(2, 2_000, on: "2026-10-30", loggedOn: "2026-11-03"),
        F.expense(3, 4_000, on: "2026-10-31", loggedOn: "2026-11-07"),
      ])

    let standings = try #require(try await MoneyReads.budgetStandings(in: store, today: F.today))
    let october = try #require(standings.homeBudget?.history?.months.last)
    #expect(!october.isClosed && october.spentMinor == 3_000, "logged after the grace: left out")
    let period = try #require(try await MoneyReads.period(in: store, range: .month, anchor: nil, today: F.today))
    #expect(period.budgets == .current(standings), "the month holding today carries the same standings")

    let close = PeriodClose(
      depositedMinor: 0, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-11-06"), spentMinor: 2_500, limitMinor: 80_000, medianExpenseMinor: 1_250)
    try await MoneyReadsFixture.seed(store, [PeriodCloseRecord(budget: HomeBudget.id, periodStart: MoneyReadsFixture.date("2026-10-01"), close: close)])
    let frozen = try #require(try await MoneyReads.budgetStandings(in: store, today: F.today)?.homeBudget?.history?.months.last)
    #expect(frozen.isClosed && frozen.source == .close(close))
    #expect(frozen.spentMinor == 2_500 && frozen.limitMinor == 80_000 && frozen.medianExpenseMinor == 1_250)
  }
}
