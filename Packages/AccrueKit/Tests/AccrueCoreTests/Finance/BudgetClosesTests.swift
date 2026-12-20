import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("Budget closes", TestTimeLimit.standard)
struct BudgetClosesTests {
  private typealias F = BudgetStandingsFixture

  private static let october = MoneyReadsFixture.date("2026-10-01")
  private static let key = PeriodCloseKey(budget: MoneyReadsFixture.mainID, periodStart: october)
  private static let usd = F.monthly(1, F.usd, limitMinor: 50_000, createdOn: "2026-10-01")

  /// The main budget from July with a 60 000 typical month and 50 000 spent in October, closing within its limit and depositing 16 000; a dollar budget from October
  /// with ten dollars spent.
  private static let seed: [any AccrueRecord] = [
    AccountSettingsRecord(), F.main(createdOn: "2026-07-01"), usd, F.expense(101, 50_000, on: "2026-07-10"), F.expense(102, 60_000, on: "2026-08-10"),
    F.expense(103, 70_000, on: "2026-09-10"), F.expense(1, 50_000, on: "2026-10-05"), F.expense(2, 1_000, F.usd, on: "2026-10-07"),
  ]

  private static func store() async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, seed)
    return store
  }

  private static func closable(in store: VaultStore, on date: LocalDate = F.today) async throws -> [ClosablePeriod] {
    try await store.read { transaction in try BudgetCloseReads.closable(in: transaction, at: MoneyReadsFixture.moment(on: date)) }
  }

  private static func october(in store: VaultStore, budget: UUID = MoneyReadsFixture.mainID, on date: LocalDate = F.today) async throws -> ClosablePeriod {
    try #require(try await closable(in: store, on: date).first { $0.key == PeriodCloseKey(budget: budget, periodStart: october) })
  }

  private static func close(_ period: ClosablePeriod, in store: VaultStore) async throws -> BudgetCloseWrite {
    try await store.write { transaction in try BudgetCloses.close(period, in: &transaction) }
  }

  private static func recorded(in store: VaultStore, key: PeriodCloseKey = key) async throws -> PeriodClose? {
    try await store.read { transaction in
      try PeriodCloseRecord.read(key: .periodClose(budget: key.budget, periodStart: key.periodStart), in: transaction).entry?.record.close
    }
  }

  @Test func shouldWriteTheCloseThePeriodWasJudgedAtOnce() async throws {
    let store = try await Self.store()
    let period = try await Self.october(in: store)
    #expect(period.outcome == .within && period.deposit == .amount(16_000))
    let expected = PeriodClose(
      depositedMinor: 16_000, currency: F.eur, closedOn: F.today, spentMinor: 50_000, limitMinor: 100_000, medianExpenseMinor: 50_000)

    #expect(try await Self.close(period, in: store) == .closed(expected))
    #expect(try await Self.recorded(in: store) == expected)
    #expect(try await Self.closable(in: store).allSatisfy { $0.key != Self.key })

    let standings = try await MoneyReads.budgetStandings(in: store, today: F.today)
    #expect(standings.standing(of: MoneyReadsFixture.mainID)?.history?.months.last?.source == .close(expected))
    #expect(try await SavingsReads.overview(in: store, today: F.today).pot(in: F.eur)?.balance.depositedMinor == 16_000)
    let logged = try await store.pendingChanges(limit: Int.max).count
    #expect(try await Self.close(period, in: store) == .alreadyClosed)
    #expect(try await store.pendingChanges(limit: Int.max).count == logged, "a second close writes nothing")
  }

  @Test func shouldNeverOverwriteACloseAnotherDeviceSentMeanwhile() async throws {
    let store = try await Self.store()
    let period = try await Self.october(in: store)
    let theirs = PeriodClose(
      depositedMinor: 4_000, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-11-20"), spentMinor: 62_000, limitMinor: 100_000, medianExpenseMinor: 31_000)
    try await MoneyReadsFixture.seed(store, [PeriodCloseRecord(budget: MoneyReadsFixture.mainID, periodStart: Self.october, close: theirs)])

    #expect(try await Self.close(period, in: store) == .alreadyClosed)
    #expect(try await Self.recorded(in: store) == theirs)
  }

  @Test func shouldFreezeWhatTheVaultHoldsWhenTheWriteCommits() async throws {
    let store = try await Self.store()
    let period = try await Self.october(in: store)
    try await MoneyReadsFixture.write(store) { transaction in _ = try ExpenseRecord.edit(id: MoneyReadsFixture.id(1), in: &transaction) { $0.amountMinor = 40_000 } }

    guard case .closed(let close) = try await Self.close(period, in: store) else { throw AccrueFixtureError(description: "the period closes") }
    #expect(close.spentMinor == 40_000 && close.depositedMinor == 26_000)
  }

  @Test func shouldWriteNothingWhenThePeriodNoLongerCloses() async throws {
    let store = try await Self.store()
    let period = try await Self.october(in: store, budget: Self.usd.id)
    try await MoneyReadsFixture.write(store) { transaction in _ = try BudgetRecord.remove(BudgetRecord.ref(Self.usd.id), in: &transaction) }

    #expect(try await Self.close(period, in: store) == .notClosable)
    #expect(try await Self.recorded(in: store, key: period.key) == nil)
  }

  @Test func shouldKeepTheEarlierCloseWholeWhenTwoDevicesCloseTheSamePeriodOffline() async throws {
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: AccrueSchema.registry))
    _ = try await replicas.write(0) { transaction in for record in Self.seed { try record.create(in: &transaction) } }
    try await replicas.settle()
    _ = try await replicas.write(1) { transaction in try ExpenseRecord.edit(id: MoneyReadsFixture.id(1), in: &transaction) { $0.amountMinor = 45_000 } }

    let days = [F.today, MoneyReadsFixture.date("2026-11-22")]
    var written = [PeriodClose]()
    for index in 0..<2 {
      let period = try await Self.october(in: await replicas.store(index), on: days[index])
      await replicas.advanceClock(of: index, by: .seconds(index + 1))
      guard case .closed(let close) = try await replicas.write(index, { transaction in try BudgetCloses.close(period, in: &transaction) }) else {
        throw AccrueFixtureError(description: "each device closes while offline")
      }
      written.append(close)
    }
    #expect(written.map(\.depositedMinor) == [16_000, 21_000] && written.map(\.closedOn) == days)
    try await replicas.settle()

    for index in 0..<2 {
      let store = await replicas.store(index)
      #expect(try await Self.recorded(in: store) == written[0], "the earlier write wins whole on replica \(index)")
      #expect(try await Self.closable(in: store).allSatisfy { $0.key != Self.key })
      #expect(try await SavingsReads.overview(in: store, today: F.today).pot(in: F.eur)?.balance.depositedMinor == 16_000, "savings count the one deposit")
    }
  }
}
