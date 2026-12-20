import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Goal edits", TestTimeLimit.standard)
struct GoalEditsTests {
  private typealias S = SavingsFixture

  private static func store(_ records: [any AccrueRecord] = []) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), S.main()] + records)
    return store
  }

  private static func draft(_ name: String = "Bike", target: Int64 = 50_000, currency: CurrencyCode = S.eur, date: String? = nil) -> GoalDraft {
    GoalDraft(name: name, symbol: "bicycle", targetMinor: target, currency: currency, targetDate: date.map(S.date))
  }

  @discardableResult
  private static func create(_ number: Int, _ draft: GoalDraft = draft(), in store: VaultStore) async throws -> SavingsGoalRecord {
    try await store.write { transaction in try GoalEdits.create(draft, id: S.goalID(number), today: S.today, in: &transaction) }
  }

  private static func refusal(in store: VaultStore, _ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async -> FinanceError? {
    do {
      try await store.write { transaction in try body(&transaction) }
      return nil
    } catch {
      switch error {
      case .aborted(let inner as FinanceError): return inner
      default: return nil
      }
    }
  }

  private static func goals(in store: VaultStore) async throws -> [SavingsGoalRecord] {
    try await store.read { transaction in try SavingsGoalRecord.listing(in: transaction) }.entries.filter { !$0.isRemoved }.map(\.record)
  }

  private static func goal(_ number: Int, in store: VaultStore) async throws -> SavingsGoalRecord {
    try #require(try await goals(in: store).first { $0.id == S.goalID(number) })
  }

  @Test func shouldCreateAGoalInItsCurrencyAfterTheLastActiveOne() async throws {
    let store = try await Self.store()
    let first = try await Self.create(1, Self.draft("  Bike  ", date: "2027-03-01"), in: store)
    let second = try await Self.create(2, Self.draft("Laptop"), in: store)
    #expect(first.name == "Bike" && first.symbol == "bicycle" && first.currency == S.eur && first.createdOn == S.today)
    #expect(first.state == .known(.active) && first.targetDate == S.date("2027-03-01"))
    #expect(first.rank < second.rank)
    #expect(try await Self.goals(in: store).count == 2)
  }

  @Test func shouldRefuseAGoalWithoutItsDetails() async throws {
    let store = try await Self.store()
    let cases: [(GoalDraft, FinanceError)] = [
      (Self.draft("   "), .goalNameRequired), (GoalDraft(name: "Bike", symbol: " ", targetMinor: 1, currency: S.eur), .goalSymbolRequired),
      (Self.draft(target: 0), .goalTargetNotPositive(0)), (Self.draft(target: -5), .goalTargetNotPositive(-5)),
      (Self.draft(date: "2026-11-20"), .goalTargetDatePassed(earliest: S.today)), (Self.draft(currency: S.usd), .currencyNotBudgeted(S.usd)),
    ]
    for (draft, expected) in cases {
      let refused = await Self.refusal(in: store) { transaction in try GoalEdits.create(draft, id: S.goalID(1), today: S.today, in: &transaction) }
      #expect(refused == expected)
    }
    try await Self.create(1, Self.draft(date: "2026-11-21"), in: store)
    #expect(await Self.refusal(in: store) { transaction in try GoalEdits.create(Self.draft(), id: S.goalID(1), today: S.today, in: &transaction) } == .goalExists(S.goalID(1)))
    #expect(try await Self.goals(in: store).count == 1, "a target date of today is allowed and refusals write nothing")

    let bare = try AccrueStore.openInMemory()
    #expect(await Self.refusal(in: bare) { transaction in try GoalEdits.create(Self.draft(), id: S.goalID(1), today: S.today, in: &transaction) } == .currencyNotBudgeted(S.eur))
  }

  @Test func shouldKeepAtMostThreeGoalsActive() async throws {
    let store = try await Self.store()
    for number in 1...3 { try await Self.create(number, in: store) }
    let fourth = await Self.refusal(in: store) { transaction in try GoalEdits.create(Self.draft(), id: S.goalID(4), today: S.today, in: &transaction) }
    #expect(fourth == .goalLimitReached(maximum: SavingsRules.maximumActiveGoals))
    try await store.write { transaction in _ = try GoalEdits.abandon(S.goalID(2), in: &transaction) }
    try await Self.create(4, in: store)
    #expect(try await Self.goal(4, in: store).rank > Self.goal(3, in: store).rank)
  }

  @Test func shouldEditTargetsOnlyOfActiveGoalsAndCheckADateOnlyWhenItMoves() async throws {
    let store = try await Self.store([S.goal(1, target: 20_000, rank: "V", targetDate: "2026-11-01")])
    let renamed = try await store.write { transaction in try GoalEdits.update(S.goalID(1), today: S.today, in: &transaction) { $0.name = "Road bike" } }
    #expect(renamed?.name == "Road bike", "a goal whose date has passed can still be renamed")
    let unchanged = try await store.write { transaction in try GoalEdits.update(S.goalID(1), today: S.today, in: &transaction) { _ in } }
    #expect(unchanged == nil)
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.update(S.goalID(1), today: S.today, in: &transaction) { $0.targetDate = S.date("2026-11-20") } }
        == .goalTargetDatePassed(earliest: S.today))
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.update(S.goalID(1), today: S.today, in: &transaction) { $0.targetMinor = 0 } } == .goalTargetNotPositive(0))
    let lowered = try await store.write { transaction in try GoalEdits.update(S.goalID(1), today: S.today, in: &transaction) { $0.targetMinor = 15_000 } }
    #expect(lowered?.targetMinor == 15_000)

    try await store.write { transaction in _ = try GoalEdits.abandon(S.goalID(1), in: &transaction) }
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.update(S.goalID(1), today: S.today, in: &transaction) { $0.targetMinor = 9_000 } }
        == .goalNotActive(S.goalID(1)))
    let symbol = try await store.write { transaction in try GoalEdits.update(S.goalID(1), today: S.today, in: &transaction) { $0.symbol = "bolt" } }
    #expect(symbol?.symbol == "bolt")
    #expect(await Self.refusal(in: store) { transaction in try GoalEdits.update(S.goalID(9), today: S.today, in: &transaction) { $0.name = "X" } } == .goalAbsent(S.goalID(9)))
  }

  @Test func shouldReorderByRewritingOnlyTheMovedGoalsRank() async throws {
    let store = try await Self.store([S.goal(1, target: 1, rank: "F"), S.goal(2, target: 1, rank: "V"), S.goal(3, target: 1, rank: "k")])
    let moved = try await store.write { transaction in try GoalEdits.reorder(S.goalID(3), toIndex: 0, in: &transaction) }
    #expect(try #require(moved).rank < (try #require(ListRank("F"))))
    let goals = try await Self.goals(in: store)
    #expect(goals.sorted(by: SavingsGoalRecord.precedes).map(\.id) == [S.goalID(3), S.goalID(1), S.goalID(2)])
    #expect(goals.first { $0.id == S.goalID(1) }?.rank.text == "F" && goals.first { $0.id == S.goalID(2) }?.rank.text == "V")

    let same = try await store.write { transaction in try GoalEdits.reorder(S.goalID(1), toIndex: 1, in: &transaction) }
    #expect(same == nil, "a goal already at its place is not written")
    let middle = try await store.write { transaction in try GoalEdits.reorder(S.goalID(3), toIndex: 9, in: &transaction) }
    #expect(try #require(middle).rank > (try #require(ListRank("V"))), "an index past the end moves the goal last")
  }

  @Test func shouldSpreadEveryRankWhenNoneFitsBetweenTwoGoalsOfTheSameRank() async throws {
    let store = try await Self.store([S.goal(1, target: 1, rank: "V"), S.goal(2, target: 1, rank: "V"), S.goal(3, target: 1, rank: "k")])
    _ = try await store.write { transaction in try GoalEdits.reorder(S.goalID(3), toIndex: 1, in: &transaction) }
    let order = try await Self.goals(in: store).sorted(by: SavingsGoalRecord.precedes)
    #expect(order.map(\.id) == [S.goalID(1), S.goalID(3), S.goalID(2)])
    #expect(order.map(\.rank.text) == ["F", "V", "k"])
  }

  @Test func shouldPlaceAGoalAfterItsNeighbourWhateverLiesBetween() async throws {
    let store = try await Self.store([
      S.goal(1, target: 1, rank: "F"), S.goal(2, target: 1, rank: "V", currency: S.usd), S.goal(3, target: 1, rank: "k"), S.goal(4, target: 1, rank: "q", state: .bought),
    ])
    _ = try await store.write { transaction in try GoalEdits.reorder(S.goalID(1), after: S.goalID(3), in: &transaction) }
    var order = try await Self.goals(in: store).filter { $0.state == .known(.active) }.sorted(by: SavingsGoalRecord.precedes).map(\.id)
    #expect(order == [S.goalID(2), S.goalID(3), S.goalID(1)], "the goal in another currency keeps its place before the neighbour")
    _ = try await store.write { transaction in try GoalEdits.reorder(S.goalID(1), after: nil, in: &transaction) }
    order = try await Self.goals(in: store).filter { $0.state == .known(.active) }.sorted(by: SavingsGoalRecord.precedes).map(\.id)
    #expect(order == [S.goalID(1), S.goalID(2), S.goalID(3)])
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.reorder(S.goalID(1), after: S.goalID(4), in: &transaction) } == .goalNotActive(S.goalID(4)))
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.reorder(S.goalID(1), after: S.goalID(1), in: &transaction) } == .goalNotActive(S.goalID(1)),
      "a goal is never its own neighbour")
  }

  @Test func shouldRefuseToReorderAGoalThatIsNotActive() async throws {
    let store = try await Self.store([S.goal(1, target: 1, rank: "V", state: .bought)])
    #expect(await Self.refusal(in: store) { transaction in try GoalEdits.reorder(S.goalID(1), toIndex: 0, in: &transaction) } == .goalNotActive(S.goalID(1)))
  }

  @Test func shouldBuyAnActiveGoalOnceAnExpenseNamesItWhateverItCost() async throws {
    let store = try await Self.store([
      S.goal(1, target: 50_000, rank: "F"), S.goal(2, target: 100, rank: "V"), S.goal(3, target: 50_000, rank: "k"),
      S.expense(1, 45_000, on: "2026-11-20", fromSavingsMinor: 20_000, goal: S.goalID(1)), S.expense(3, 45_000, S.usd, on: "2026-11-20", goal: S.goalID(3)),
    ])
    let bought = try await store.write { transaction in try GoalEdits.markBought(S.goalID(1), in: &transaction) }
    #expect(bought.state == .known(.bought))
    #expect(try await Self.goal(1, in: store) == bought)
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.markBought(S.goalID(1), in: &transaction) } == .goalNotActive(S.goalID(1)), "a goal is bought once")

    #expect(await Self.refusal(in: store) { transaction in try GoalEdits.markBought(S.goalID(2), in: &transaction) } == .goalNotPurchased(S.goalID(2)))
    try await MoneyReadsFixture.seed(store, [S.expense(2, 20_000, on: "2026-11-20", goal: S.goalID(2))])
    try await store.write { transaction in try GoalEdits.markBought(S.goalID(2), in: &transaction) }
    #expect(try await Self.goal(2, in: store).state == .known(.bought), "a purchase far over its target still buys it")

    try await store.write { transaction in try GoalEdits.markBought(S.goalID(3), in: &transaction) }
    #expect(try await Self.goal(3, in: store).state == .known(.bought), "a purchase merged in another currency still buys it")
    #expect(await Self.refusal(in: store) { transaction in try GoalEdits.markBought(S.goalID(9), in: &transaction) } == .goalAbsent(S.goalID(9)))
  }

  @Test func shouldNotCountADeletedExpenseAsThePurchase() async throws {
    let store = try await Self.store([S.goal(1, target: 50_000, rank: "V"), S.expense(1, 45_000, on: "2026-11-20", goal: S.goalID(1))])
    try await store.write { transaction in _ = try ExpenseEdits.delete(MoneyReadsFixture.id(1), in: &transaction) }
    #expect(await Self.refusal(in: store) { transaction in try GoalEdits.markBought(S.goalID(1), in: &transaction) } == .goalNotPurchased(S.goalID(1)))
    #expect(try await Self.goal(1, in: store).state == .known(.active))
  }

  @Test func shouldReturnAnAbandonedOrDeletedGoalsShareToSavings() async throws {
    let store = try await Self.store([
      S.deposit("2026-10", 30_000), S.goal(1, target: 20_000, rank: "F"), S.goal(2, target: 20_000, rank: "V"), S.goal(3, target: 20_000, rank: "k"),
    ])
    func shares() async throws -> [Int64] {
      try #require(try await SavingsReads.overview(in: store, today: S.today).pot(in: S.eur)).allocation.active.map(\.shareMinor)
    }
    #expect(try await shares() == [20_000, 10_000, 0])
    let abandoned = try await store.write { transaction in try GoalEdits.abandon(S.goalID(1), in: &transaction) }
    #expect(abandoned.state == .known(.abandoned))
    #expect(try await shares() == [20_000, 10_000])
    #expect(await Self.refusal(in: store) { transaction in _ = try GoalEdits.abandon(S.goalID(1), in: &transaction) } == .goalNotActive(S.goalID(1)))
    try await store.write { transaction in try GoalEdits.delete(S.goalID(2), in: &transaction) }
    #expect(try await shares() == [20_000])
    try await store.write { transaction in try GoalEdits.delete(S.goalID(1), in: &transaction) }
    #expect(await Self.refusal(in: store) { transaction in try GoalEdits.delete(S.goalID(1), in: &transaction) } == .goalAbsent(S.goalID(1)))
  }

  @Test func shouldHoldThreeActiveGoalsPerCurrencyAndKeepAGoalsCurrency() async throws {
    let store = try await Self.store([MoneyReadsFixture.monthly("USD")])
    for number in 1...3 { try await Self.create(number, in: store) }
    let dollars = try await Self.create(4, Self.draft(currency: S.usd), in: store)
    #expect(dollars.currency == S.usd, "three euro goals leave room for a dollar one")
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.create(Self.draft(), id: S.goalID(5), today: S.today, in: &transaction) }
        == .goalLimitReached(maximum: SavingsRules.maximumActiveGoals))
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.update(S.goalID(4), today: S.today, in: &transaction) { $0.currency = S.eur } } == .goalCurrencyFixed)
  }

  @Test func shouldNeedAMonthlyBudgetAndNotJustATripInTheGoalsCurrency() async throws {
    let store = try await Self.store([BudgetStandingsFixture.trip(1, S.usd, limitMinor: 100, from: "2026-11-01", through: "2026-11-30")])
    #expect(
      await Self.refusal(in: store) { transaction in try GoalEdits.create(Self.draft(currency: S.usd), id: S.goalID(1), today: S.today, in: &transaction) }
        == .currencyNotBudgeted(S.usd))
  }
}
