import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

/// An edit never changes what an ended period is judged against or counted from once it waits for its close or has closed.
@Suite("Closed period edits", TestTimeLimit.quick)
struct ClosedPeriodEditsTests {
  private typealias F = BudgetFixture

  private static let trip = F.id(2)

  private static func day(_ text: String) -> LocalDate {
    F.date(text)
  }

  /// The main budget created on `created` at 10 000, with an expense on each of `days`.
  private static func store(created: String = "2026-01-01", expensesOn days: [String] = []) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(limitMinor: 10_000, createdOn: created), MoneyReadsFixture.monthly("USD")])
    for (index, day) in days.enumerated() { try await create(expense(90 + index, on: day), in: store) }
    return store
  }

  private static func limit(_ minor: Int64, on date: String, in store: VaultStore) async throws {
    _ = try await store.write { transaction in try BudgetEdits.update(MoneyReadsFixture.mainID, today: day(date), in: &transaction) { $0.limitMinor = minor } }
  }

  private static func refusal(_ body: () async throws -> Void) async throws -> FinanceError? {
    do {
      try await body()
      return nil
    } catch {
      guard case StoreError.aborted(let inner) = error else { throw error }
      guard let finance = inner as? FinanceError else { throw error }
      return finance
    }
  }

  private static func main(in store: VaultStore) async throws -> LiveBudget {
    try #require(try await F.budgets(in: store).budget(MoneyReadsFixture.mainID))
  }

  private static func closable(in store: VaultStore, on date: String) async throws -> [ClosablePeriod] {
    try await store.read { transaction in try BudgetCloseReads.closable(in: transaction, at: MoneyReadsFixture.moment(on: day(date))) }
  }

  /// Closes `budget`'s period starting on `start`, as the closer would on `date`.
  private static func close(_ budget: UUID = MoneyReadsFixture.mainID, from start: String, on date: String, in store: VaultStore) async throws {
    let period = try #require(try await closable(in: store, on: date).first { $0.key == PeriodCloseKey(budget: budget, periodStart: day(start)) })
    let written = try await store.write { transaction in
      try BudgetCloses.close(period, in: &transaction)
    }
    guard case .closed = written else { throw AccrueFixtureError(description: "the period closes") }
  }

  private static func create(_ expense: ExpenseRecord, in store: VaultStore) async throws {
    _ = try await store.write { transaction in try ExpenseEdits.create(expense, today: expense.occurredOn, in: &transaction) }
  }

  private static func edit(_ id: UUID, on date: String, in store: VaultStore, _ change: @escaping @Sendable (inout ExpenseRecord) -> Void) async throws {
    _ = try await store.write { transaction in
      try ExpenseEdits.update(id, at: MoneyReadsFixture.moment(on: day(date)), in: &transaction) { expense throws(AccrueRecordError) in change(&expense) }
    }
  }

  private static func expense(_ number: Int, on date: String, loggedOn: String? = nil, budget: UUID? = nil) -> ExpenseRecord {
    BudgetStandingsFixture.expense(number, 1_000, on: date, loggedOn: loggedOn, budget: budget)
  }

  @Test func shouldRefuseALimitEditThatWouldJudgeAMonthStillToCloseAgainstALaterLimit() async throws {
    let store = try await Self.store(expensesOn: ["2026-01-10", "2026-02-05"])
    try await Self.limit(8_000, on: "2026-02-10", in: store)
    #expect(try await Self.main(in: store).limitMinor(for: BudgetPeriod(span: try #require(DateSpan.month(of: Self.day("2026-01-15"))))) == 10_000)

    let refused = try await Self.refusal { try await Self.limit(6_000, on: "2026-03-10", in: store) }
    #expect(refused == .limitFixedUntilClosed(periodStart: Self.day("2026-01-01")), "January has not closed: two slots cannot keep its limit")
    let january = try #require(try await Self.closable(in: store, on: "2026-03-10").first { $0.period.start == Self.day("2026-01-01") })
    #expect(january.limitMinor == 10_000, "January is still judged against the limit it had")

    try await Self.close(from: "2026-01-01", on: "2026-03-10", in: store)
    try await Self.limit(6_000, on: "2026-03-10", in: store)
    let main = try await Self.main(in: store)
    #expect(main.limitMinor(on: Self.day("2026-02-28")) == 8_000, "February, still to close, keeps its limit")
    #expect(main.limitMinor(on: Self.day("2026-03-10")) == 6_000)
  }

  @Test func shouldTakeALimitEditWhileNoOlderPeriodWaitsForItsClose() async throws {
    let empty = try await Self.store()
    try await Self.limit(8_000, on: "2026-02-10", in: empty)
    try await Self.limit(6_000, on: "2026-03-10", in: empty)
    #expect(try await Self.main(in: empty).limitMinor(on: Self.day("2026-03-10")) == 6_000, "months without an expense never close, so nothing waits")

    let steady = try await Self.store(expensesOn: ["2026-01-10", "2026-02-05"])
    try await Self.limit(6_000, on: "2026-03-10", in: steady)
    #expect(try await Self.main(in: steady).limitMinor(on: Self.day("2026-01-31")) == 10_000, "a first change keeps every earlier month's limit")
  }

  @Test func shouldRefuseLoweringAnEndedTripsLimitBeforeItCloses() async throws {
    let store = try await Self.store()
    _ = try await store.write { transaction in
      try BudgetEdits.create(F.trip("Porto", F.eur, limitMinor: 5_000, from: "2026-02-02", through: "2026-02-06"), id: Self.trip, today: Self.day("2026-02-02"), in: &transaction)
    }
    try await Self.create(Self.expense(1, on: "2026-02-03"), in: store)
    let lower = { (date: String) in
      _ = try await store.write { transaction in try BudgetEdits.update(Self.trip, today: Self.day(date), in: &transaction) { $0.limitMinor = 4_000 } }
    }
    #expect(try await Self.refusal { try await lower("2026-02-08") } == .limitFixedUntilClosed(periodStart: Self.day("2026-02-02")))
    try await Self.close(Self.trip, from: "2026-02-02", on: "2026-02-11", in: store)
    try await lower("2026-02-11")
  }

  @Test func shouldRefuseRedatingAnExpenseIntoAClosedMonth() async throws {
    let store = try await Self.store(created: "2026-10-01")
    let november = Self.expense(1, on: "2026-11-12")
    let october = Self.expense(2, on: "2026-10-20")
    try await Self.create(november, in: store)
    try await Self.create(october, in: store)
    try await Self.edit(november.id, on: "2026-11-13", in: store) { $0.occurredOn = Self.day("2026-10-25") }
    try await Self.edit(november.id, on: "2026-11-13", in: store) { $0.occurredOn = Self.day("2026-11-12") }
    try await Self.close(from: "2026-10-01", on: "2026-11-21", in: store)

    let refused = try await Self.refusal {
      try await Self.edit(november.id, on: "2026-11-21", in: store) { $0.occurredOn = Self.day("2026-10-25") }
    }
    #expect(refused == .periodClosed(periodStart: Self.day("2026-10-01")), "October's close no longer counts it, and November would lose it")
    try await Self.edit(november.id, on: "2026-11-21", in: store) { $0.occurredOn = Self.day("2026-11-03") }
    try await Self.edit(october.id, on: "2026-11-21", in: store) { $0.occurredOn = Self.day("2026-10-02") }
    try await Self.edit(october.id, on: "2026-11-21", in: store) { $0.occurredOn = Self.day("2026-11-04") }
    let ledger = try await FinanceFixture.ledger(in: store)
    #expect(ledger.expenses.map(\.occurredOn).sorted() == [Self.day("2026-11-03"), Self.day("2026-11-04")], "within one period, and out of a closed one")
  }

  @Test func shouldTellAnExpenseInAClosedPeriodFromOneThatStillCounts() async throws {
    let store = try await Self.store(created: "2026-10-01")
    try await Self.create(Self.expense(1, on: "2026-10-20"), in: store)
    let budgets = try await F.budgets(in: store)
    let october = PeriodCloseKey(budget: MoneyReadsFixture.mainID, periodStart: Self.day("2026-10-01"))
    let closed = { (expense: ExpenseRecord, closes: Set<PeriodCloseKey>) in
      ExpenseEdits.closedPeriod(of: expense, subscriptionOverride: nil, budgets: budgets, closed: closes)
    }
    #expect(closed(Self.expense(2, on: "2026-10-31"), []) == nil)
    #expect(closed(Self.expense(2, on: "2026-10-31"), [october]) == october)
    #expect(closed(Self.expense(2, on: "2026-11-01"), [october]) == nil)
  }

  @Test func shouldRefuseMovingAnExpenseIntoAClosedTripByDateOrOverride() async throws {
    let store = try await Self.store(created: "2026-10-01")
    _ = try await store.write { transaction in
      try BudgetEdits.create(F.trip("Porto", F.eur, limitMinor: 5_000, from: "2026-10-03", through: "2026-10-10"), id: Self.trip, today: Self.day("2026-10-03"), in: &transaction)
    }
    try await Self.create(Self.expense(1, on: "2026-10-04"), in: store)
    let kept = Self.expense(2, on: "2026-10-05", budget: MoneyReadsFixture.mainID)
    let november = Self.expense(3, on: "2026-11-12", budget: Self.trip)
    try await Self.create(kept, in: store)
    try await Self.create(november, in: store)
    try await Self.close(Self.trip, from: "2026-10-03", on: "2026-11-21", in: store)

    let start = Self.day("2026-10-03")
    #expect(
      try await Self.refusal { try await Self.edit(november.id, on: "2026-11-21", in: store) { $0.occurredOn = Self.day("2026-10-06") } }
        == .periodClosed(periodStart: start), "the override names the trip, which covers the new date")
    #expect(try await Self.refusal { try await Self.edit(kept.id, on: "2026-11-21", in: store) { $0.budget = nil } } == .periodClosed(periodStart: start))
  }

  @Test func shouldRefuseMovingAStartedTripsEndAcrossAClosedPeriod() async throws {
    let store = try await Self.store(created: "2026-10-01")
    _ = try await store.write { transaction in
      try BudgetEdits.create(F.trip("Porto", F.eur, limitMinor: 5_000, from: "2026-10-30", through: "2026-11-15"), id: Self.trip, today: Self.day("2026-10-30"), in: &transaction)
    }
    try await Self.create(Self.expense(1, on: "2026-11-02"), in: store)
    try await Self.create(Self.expense(2, on: "2026-10-05"), in: store)
    try await Self.close(from: "2026-10-01", on: "2026-11-10", in: store)
    let end = { (through: String, date: String) in
      _ = try await store.write { transaction in
        try BudgetEdits.update(Self.trip, today: Self.day(date), in: &transaction) { $0.period = .trip(from: Self.day("2026-10-30"), through: Self.day(through)) }
      }
    }

    #expect(
      try await Self.refusal { try await end("2026-10-30", "2026-11-10") } == .tripDaysClosed(periodStart: Self.day("2026-10-01")),
      "October 31 would go back to the main budget's closed October")
    try await end("2026-11-12", "2026-11-10")
    try await end("2026-11-14", "2026-11-10")
    try await Self.close(Self.trip, from: "2026-10-30", on: "2026-11-20", in: store)
    #expect(
      try await Self.refusal { try await end("2026-11-18", "2026-11-20") } == .tripDaysClosed(periodStart: Self.day("2026-10-30")), "a closed trip keeps its end")
  }

  @Test func shouldKeepATripsDaysInAMonthReducedForTripsUntilAndAfterItCloses() async throws {
    let store = try await Self.store(expensesOn: ["2026-01-10"])
    let january = Self.day("2026-01-01")
    _ = try await store.write { transaction in try BudgetEdits.update(MoneyReadsFixture.mainID, today: Self.day("2026-01-01"), in: &transaction) { $0.reducesForTrips = true } }
    _ = try await store.write { transaction in
      try BudgetEdits.create(F.trip("Goa", F.usd, limitMinor: 5_000, from: "2026-01-20", through: "2026-01-31"), id: Self.trip, today: Self.day("2026-01-20"), in: &transaction)
    }
    let delete = { (date: String) in
      _ = try await store.write { transaction in try BudgetEdits.delete(Self.trip, today: Self.day(date), in: &transaction) }
    }
    let end = { (through: String, date: String) in
      _ = try await store.write { transaction in
        try BudgetEdits.update(Self.trip, today: Self.day(date), in: &transaction) { $0.period = .trip(from: Self.day("2026-01-20"), through: Self.day(through)) }
      }
    }

    #expect(try await Self.refusal { try await delete("2026-02-02") } == .limitFixedUntilClosed(periodStart: january), "January waits to close")
    #expect(try await Self.refusal { try await end("2026-01-25", "2026-02-02") } == .limitFixedUntilClosed(periodStart: january))
    try await end("2026-02-05", "2026-02-02")
    #expect(try await Self.main(in: store).limitMinor(for: BudgetPeriod(span: try #require(DateSpan.month(of: january)))) == 10_000)

    try await Self.close(from: "2026-01-01", on: "2026-02-05", in: store)
    #expect(try await Self.refusal { try await delete("2026-02-06") } == .tripDaysClosed(periodStart: january), "January has closed")
    #expect(try await Self.refusal { try await end("2026-01-31", "2026-02-06") } == nil, "February is neither closed nor waiting")
  }
}
