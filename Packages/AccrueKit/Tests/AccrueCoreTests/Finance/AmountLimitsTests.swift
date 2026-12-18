import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Amount limits in typed writes", TestTimeLimit.standard)
struct AmountLimitsTests {
  private static let id = MoneyReadsFixture.id(1)
  private static let eurCeiling: Int64 = 999_999_999_999

  private static func moment(hour: Int = 12) -> EditMoment {
    MoneyReadsFixture.moment(on: MoneyReadsFixture.date("2026-11-21"), hour: hour)
  }

  private static func store(_ records: [any AccrueRecord] = []) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.settings(budgetMinor: 100_000)] + records)
    return store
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

  private static func goal(_ target: Int64) -> GoalDraft { GoalDraft(name: "Bike", symbol: "bicycle", targetMinor: target) }

  private static func budget(limit: Int64, oneOff: Int64? = nil) -> BudgetDraft {
    BudgetDraft(name: "Pounds", currency: MoneyReadsFixture.currency("GBP"), limitMinor: limit, period: .monthly, oneOffFromMinor: oneOff)
  }

  private static func create(_ amount: Int64, currency: String = "EUR", manualRate: String? = nil, in store: VaultStore) async -> FinanceError? {
    var expense = MoneyReadsFixture.expense(1, amount, currency, on: "2026-11-20")
    expense.manualRate = manualRate.map { ManualRate(rate: MoneyReadsFixture.decimal($0), quote: MoneyReadsFixture.currency("EUR")) }
    let written = expense
    return await refusal(in: store) { transaction in _ = try ExpenseEdits.create(written, today: moment().today, in: &transaction) }
  }

  @Test func shouldRefuseANewExpenseOfZeroOrPastTheCeiling() async throws {
    let store = try await Self.store()
    #expect(await Self.create(0, in: store) == .amountNotPositive(0))
    #expect(await Self.create(Self.eurCeiling + 1, in: store) == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(await Self.create(10_000_000_000, currency: "JPY", in: store) == .amountAboveMaximum(maximumMinor: 9_999_999_999))
    #expect(await Self.create(10_000_000_000_000, currency: "KWD", in: store) == .amountAboveMaximum(maximumMinor: 9_999_999_999_999))
    #expect(await Self.create(Self.eurCeiling, in: store) == nil)
  }

  @Test func shouldRefuseATypedRateAboveSixWholeDigits() async throws {
    let store = try await Self.store()
    #expect(await Self.create(1_500, currency: "JPY", manualRate: "1000000", in: store) == .rateAboveMaximum(MoneyReadsFixture.decimal("1000000")))
    #expect(await Self.create(1_500, currency: "JPY", manualRate: "999999.99999999", in: store) == nil)
  }

  @Test func shouldBringADeletedExpenseBackAsItWasEvenAtZero() async throws {
    let store = try await Self.store([MoneyReadsFixture.expense(1, 0, "EUR", on: "2026-11-20")])
    _ = try await store.write { transaction in try ExpenseEdits.delete(Self.id, in: &transaction) }
    #expect(await Self.create(0, in: store) == nil, "an undo of a deleted free or refunded expense is not a new one")
    #expect(await Self.create(Self.eurCeiling + 1, in: store) != nil)
  }

  @Test func shouldRefuseAnEditToZeroOrPastTheCeilingButNotARefundNorAnUnchangedZero() async throws {
    let store = try await Self.store([MoneyReadsFixture.expense(1, 2_000, "EUR", on: "2026-11-20"), MoneyReadsFixture.expense(2, 0, "EUR", on: "2026-11-20")])
    #expect(
      await Self.refusal(in: store) { transaction in try ExpenseEdits.update(Self.id, at: Self.moment(), in: &transaction) { $0.amountMinor = 0 } }
        == .amountNotPositive(0))
    #expect(
      await Self.refusal(in: store) { transaction in
        try ExpenseEdits.update(Self.id, at: Self.moment(), in: &transaction) { $0.amountMinor = Self.eurCeiling + 1 }
      } == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: store) { transaction in try ExpenseEdits.update(MoneyReadsFixture.id(2), at: Self.moment(), in: &transaction) { $0.note = "Free" } }
        == nil, "a saved zero stays editable while its amount is unchanged")
    #expect(
      await Self.refusal(in: store) { transaction in try ExpenseEdits.refund(Self.id, amount: .full, at: Self.moment(hour: 13), in: &transaction) } == nil,
      "a full refund moves the amount to zero")
  }

  @Test func shouldRefuseAGoalTargetPastTheCeilingAndKeepRefusingZero() async throws {
    let store = try await Self.store([SavingsFixture.home()])
    let today = SavingsFixture.today
    #expect(
      await Self.refusal(in: store) { transaction in _ = try GoalEdits.create(Self.goal(0), id: MoneyReadsFixture.id(1), today: today, in: &transaction) }
        == .goalTargetNotPositive(0))
    #expect(
      await Self.refusal(in: store) { transaction in _ = try GoalEdits.create(Self.goal(Self.eurCeiling + 1), id: MoneyReadsFixture.id(1), today: today, in: &transaction) }
        == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: store) { transaction in _ = try GoalEdits.create(Self.goal(Self.eurCeiling), id: MoneyReadsFixture.id(1), today: today, in: &transaction) } == nil)
  }

  @Test func shouldHoldABudgetLimitAndThresholdToTheCeilingButAllowZero() async throws {
    let store = try await Self.store()
    let today = MoneyReadsFixture.date("2026-11-21")
    #expect(
      await Self.refusal(in: store) { transaction in
        _ = try BudgetEdits.create(Self.budget(limit: Self.eurCeiling + 1), id: MoneyReadsFixture.id(5), today: today, in: &transaction)
      }
        == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: store) { transaction in
        _ = try BudgetEdits.create(Self.budget(limit: 1, oneOff: Self.eurCeiling + 1), id: MoneyReadsFixture.id(5), today: today, in: &transaction)
      } == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: store) { transaction in _ = try BudgetEdits.create(Self.budget(limit: 0), id: MoneyReadsFixture.id(5), today: today, in: &transaction) } == nil)
  }
}
