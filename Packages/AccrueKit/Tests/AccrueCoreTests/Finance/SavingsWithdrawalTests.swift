import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Savings withdrawals", TestTimeLimit.standard)
struct SavingsWithdrawalTests {
  private typealias S = SavingsFixture

  /// Savings hold 30 000 and the budget's limit lets them go 100 000 below zero; the typical single expense is 2 000, so a one-off is 20 000 or more.
  private static func store(_ records: [any AccrueRecord] = []) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), S.main()] + S.steadyDeposits + records)
    return store
  }

  private static var moment: EditMoment { MoneyReadsFixture.moment(on: S.today) }

  private static func create(_ expense: ExpenseRecord, in store: VaultStore) async throws {
    _ = try await store.write { transaction in try ExpenseEdits.create(expense, today: moment.today, in: &transaction) }
  }

  private static func refusal(creating expense: ExpenseRecord, in store: VaultStore) async -> FinanceError? {
    await refusal(in: store) { transaction in _ = try ExpenseEdits.create(expense, today: moment.today, in: &transaction) }
  }

  private static func refusal(updating number: Int, in store: VaultStore, _ change: @escaping @Sendable (inout ExpenseRecord) -> Void) async -> FinanceError? {
    await refusal(in: store) { transaction in _ = try ExpenseEdits.update(MoneyReadsFixture.id(number), at: moment, in: &transaction) { change(&$0) } }
  }

  private static func refusal(in store: VaultStore, _ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async -> FinanceError? {
    do {
      try await store.write { transaction in try body(&transaction) }
      return nil
    } catch {
      guard case .aborted(let inner as FinanceError) = error else { return .store("unexpected \(error)") }
      return inner
    }
  }

  private static func balance(of currency: CurrencyCode = S.eur, in store: VaultStore) async throws -> SavingsBalance {
    try #require(try await SavingsReads.overview(in: store, today: S.today).pot(in: currency)).balance
  }

  @Test func shouldRefuseAPartFromSavingsThatIsNotAboveZeroOrIsAboveTheAmount() async throws {
    let store = try await Self.store()
    #expect(await Self.refusal(creating: S.expense(1, 30_000, on: "2026-11-20", fromSavingsMinor: 0), in: store) == .savingsNotPositive(0))
    #expect(await Self.refusal(creating: S.expense(1, 30_000, on: "2026-11-20", fromSavingsMinor: -1), in: store) == .savingsNotPositive(-1))
    #expect(
      await Self.refusal(creating: S.expense(1, 30_000, on: "2026-11-20", fromSavingsMinor: 30_001), in: store)
        == .savingsExceedsAmount(savings: 30_001, amount: 30_000))
    #expect(try await Self.balance(in: store).withdrawnMinor == 0)
  }

  @Test func shouldDrawOnlyForAOneOff() async throws {
    let store = try await Self.store()
    #expect(await Self.refusal(creating: S.expense(1, 19_999, on: "2026-11-20", fromSavingsMinor: 5_000), in: store) == .notOneOff(thresholdMinor: 20_000))
    try await Self.create(S.expense(1, 20_000, on: "2026-11-20", fromSavingsMinor: 5_000), in: store)
    #expect(try await Self.balance(in: store).balanceMinor == 25_000)
  }

  @Test func shouldRefuseADrawWhenTheBudgetHasNoOneOffThreshold() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), S.main(limitMinor: nil, createdOn: "2026-11-01")])
    #expect(await Self.refusal(creating: S.expense(1, 90_000, on: "2026-11-20", fromSavingsMinor: 1), in: store) == .notOneOff(thresholdMinor: nil))
  }

  @Test func shouldDrawNoMoreThanSavingsHaveAvailable() async throws {
    let store = try await Self.store()
    #expect(
      await Self.refusal(creating: S.expense(1, 200_000, on: "2026-11-20", fromSavingsMinor: 130_001), in: store) == .savingsInsufficient(availableMinor: 130_000))
    try await Self.create(S.expense(1, 200_000, on: "2026-11-20", fromSavingsMinor: 130_000), in: store)
    let borrowed = try await Self.balance(in: store)
    #expect(borrowed.balanceMinor == -100_000 && borrowed.availableMinor == 0 && borrowed.standing == .repaying(owedMinor: 100_000))
    #expect(await Self.refusal(creating: S.expense(2, 50_000, on: "2026-11-20", fromSavingsMinor: 1), in: store) == .savingsInsufficient(availableMinor: 0))
  }

  @Test func shouldShowDrawsFromTwoDevicesBelowTheFloorAndBlockAnyFurtherOne() async throws {
    let store = try await Self.store([
      S.expense(1, 90_000, on: "2026-11-19", fromSavingsMinor: 80_000), S.expense(2, 90_000, on: "2026-11-20", fromSavingsMinor: 80_000),
    ])
    let merged = try await Self.balance(in: store)
    #expect(merged.balanceMinor == -130_000, "each draw fit on its own device; together they go past the floor and are shown as they are")
    #expect(merged.availableMinor == 0)
    #expect(await Self.refusal(creating: S.expense(3, 50_000, on: "2026-11-21", fromSavingsMinor: 1), in: store) == .savingsInsufficient(availableMinor: 0))
    _ = try await store.write { transaction in
      try ExpenseEdits.update(MoneyReadsFixture.id(1), at: Self.moment, in: &transaction) { $0.fromSavingsMinor = 70_000 }
    }
    #expect(try await Self.balance(in: store).balanceMinor == -120_000, "lowering a draw is always allowed")
  }

  @Test func shouldLetAGoalPurchaseDrawWithoutBeingAOneOff() async throws {
    let store = try await Self.store([S.goal(1, target: 50_000, rank: "V")])
    try await Self.create(S.expense(1, 1_000, on: "2026-11-20", fromSavingsMinor: 1_000, goal: S.goalID(1)), in: store)
    #expect(try await Self.balance(in: store).withdrawnMinor == 1_000)
  }

  @Test func shouldRefuseAGoalThatIsAbsentOrNotActive() async throws {
    let store = try await Self.store([S.goal(1, target: 50_000, rank: "V", state: .abandoned)])
    #expect(await Self.refusal(creating: S.expense(1, 1_000, on: "2026-11-20", goal: S.goalID(9)), in: store) == .goalAbsent(S.goalID(9)))
    #expect(await Self.refusal(creating: S.expense(1, 1_000, on: "2026-11-20", fromSavingsMinor: 1_000, goal: S.goalID(1)), in: store) == .goalNotActive(S.goalID(1)))
  }

  @Test func shouldBuyAGoalOnlyOnceItsCoolingOffHasPassedByTheExpensesDateAndToday() async throws {
    let store = try await Self.store([
      S.goal(1, target: 50_000, rank: "1", createdOn: "2026-11-18"), S.goal(2, target: 50_000, rank: "V", createdOn: "2026-11-19"),
      S.goal(3, target: 50_000, rank: "k", createdOn: "2026-11-15"),
    ])
    try await Self.create(S.expense(1, 1_000, on: "2026-11-21", fromSavingsMinor: 1_000, goal: S.goalID(1)), in: store)
    #expect(
      await Self.refusal(creating: S.expense(2, 1_000, on: "2026-11-21", fromSavingsMinor: 1_000, goal: S.goalID(2)), in: store)
        == .coolingOffNotMet(buyFrom: S.date("2026-11-22")), "two days are not three")
    #expect(
      await Self.refusal(creating: S.expense(2, 1_000, on: "2026-11-25", goal: S.goalID(2)), in: store) == .coolingOffNotMet(buyFrom: S.date("2026-11-22")),
      "dating the purchase ahead does not shorten the cooling-off, even without a draw")
    #expect(
      await Self.refusal(creating: S.expense(2, 1_000, on: "2026-11-17", fromSavingsMinor: 1_000, goal: S.goalID(3)), in: store)
        == .coolingOffNotMet(buyFrom: S.date("2026-11-18")), "a purchase dated inside the cooling-off is refused")
  }

  @Test func shouldCheckAnEditOnlyWhenItDrawsMoreOrNamesAnotherGoal() async throws {
    let store = try await Self.store([S.goal(1, target: 50_000, rank: "V")])
    try await Self.create(S.expense(1, 25_000, on: "2026-11-20", fromSavingsMinor: 10_000), in: store)
    _ = try await store.write { transaction in
      try ExpenseEdits.update(MoneyReadsFixture.id(1), at: Self.moment, in: &transaction) { expense in
        expense.amountMinor = 15_000
        expense.fromSavingsMinor = 8_000
      }
    }
    #expect(try await Self.balance(in: store).withdrawnMinor == 8_000, "an amount below the one-off threshold keeps a draw that falls")
    #expect(await Self.refusal(updating: 1, in: store) { $0.fromSavingsMinor = 9_000 } == .notOneOff(thresholdMinor: 20_000), "a draw that rises is checked again")
    #expect(await Self.refusal(updating: 1, in: store) { $0.amountMinor = 7_000 } == .savingsExceedsAmount(savings: 8_000, amount: 7_000))

    try await Self.create(S.expense(2, 1_000, on: "2026-11-20", fromSavingsMinor: 1_000, goal: S.goalID(1)), in: store)
    _ = try await store.write { transaction in try GoalEdits.markBought(S.goalID(1), in: &transaction) }
    _ = try await store.write { transaction in
      try ExpenseEdits.update(MoneyReadsFixture.id(2), at: Self.moment, in: &transaction) { $0.note = "the bell" }
    }
    #expect(await Self.refusal(updating: 2, in: store) { $0.goal = nil } == .notOneOff(thresholdMinor: 20_000), "a draw that no longer buys a goal must be a one-off")
  }

  @Test func shouldAcceptANoteEditOfAnExpenseWhoseMergedDrawExceedsItsAmount() async throws {
    let store = try await Self.store([S.expense(1, 10_000, on: "2026-11-20", fromSavingsMinor: 15_000)])
    let edited = try await store.write { transaction in
      try ExpenseEdits.update(MoneyReadsFixture.id(1), at: Self.moment, in: &transaction) { $0.note = "returned the box" }
    }
    #expect(edited != nil, "a draw read clamped to the amount has neither risen nor moved")
  }

  @Test func shouldStillRefundAnExpenseThatDrewOnSavings() async throws {
    let store = try await Self.store()
    try await Self.create(S.expense(1, 25_000, on: "2026-11-20", fromSavingsMinor: 25_000), in: store)
    _ = try await store.write { transaction in try ExpenseEdits.refund(MoneyReadsFixture.id(1), amount: .partial(10_000), at: Self.moment, in: &transaction) }
    #expect(try await Self.balance(in: store).withdrawnMinor == 15_000, "the refund returns what no longer fits to savings")
  }

  @Test func shouldDrawOnlyOnTheSavingsOfTheExpensesOwnCurrency() async throws {
    var dollars = MoneyReadsFixture.monthly("USD")
    dollars.limitMinor = 10_000
    dollars.oneOffFromMinor = 20_000
    let store = try await Self.store([dollars, S.deposit("2026-10", 5_000, budget: dollars.id, currency: S.usd), S.goal(1, target: 50_000, rank: "V")])
    #expect(
      await Self.refusal(creating: S.expense(1, 50_000, S.usd, on: "2026-11-20", fromSavingsMinor: 15_001), in: store) == .savingsInsufficient(availableMinor: 15_000),
      "the euros saved lend nothing to dollars")
    #expect(
      await Self.refusal(creating: S.expense(1, 5_000, S.usd, on: "2026-11-20", goal: S.goalID(1)), in: store) == .currencyMismatch(S.usd, S.eur),
      "a goal is bought in its own currency")
    try await Self.create(S.expense(1, 50_000, S.usd, on: "2026-11-20", fromSavingsMinor: 15_000), in: store)
    #expect(try await Self.balance(of: S.usd, in: store).balanceMinor == -10_000)
    let euros = try await Self.balance(in: store)
    #expect(euros.withdrawnMinor == 0 && euros.balanceMinor == 30_000)
  }
}
