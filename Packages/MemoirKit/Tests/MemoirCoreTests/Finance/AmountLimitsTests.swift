import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Amount limits in typed writes", TestTimeLimit.standard)
struct AmountLimitsTests {
  private static let id = MoneyReadsFixture.id(1)
  private static let eurCeiling: Int64 = 999_999_999_999

  private static func issuer(hour: Int = 12) -> CommandIssuer {
    MoneyReadsFixture.issuer(on: MoneyReadsFixture.date("2026-11-21"), hour: hour)
  }

  private static func stores(_ records: [any MemoirRecord] = []) async throws -> MemoirStores {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(stores.main, [MoneyReadsFixture.settings(budgetMinor: 100_000)] + records)
    return stores
  }

  private static func refusal(in stores: MemoirStores, _ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async -> FinanceError? {
    do {
      try await stores.main.write { transaction in try body(&transaction) }
      return nil
    } catch {
      switch error {
      case .aborted(let inner as FinanceError): return inner
      case .aborted(CommandIssueError.refused(.finance(let inner))): return inner
      default: return nil
      }
    }
  }

  private static func goal(_ target: Int64) -> GoalDraft { GoalDraft(name: "Bike", symbol: "bicycle", targetMinor: target) }

  private static func budget(limit: Int64, oneOff: Int64? = nil) -> BudgetDraft {
    BudgetDraft(name: "Pounds", currency: MoneyReadsFixture.currency("GBP"), limitMinor: limit, period: .monthly, oneOffFromMinor: oneOff)
  }

  private static func create(_ amount: Int64, currency: String = "EUR", manualRate: String? = nil, in stores: MemoirStores) async -> FinanceError? {
    var expense = MoneyReadsFixture.expense(1, amount, currency, on: "2026-11-20")
    expense.manualRate = manualRate.map { ManualRate(rate: MoneyReadsFixture.decimal($0), quote: MoneyReadsFixture.currency("EUR")) }
    let written = expense
    return await refusal(in: stores) { transaction in _ = try ExpenseEdits.create(written, issuer: issuer(), in: &transaction) }
  }

  @Test func shouldRefuseANewExpenseOfZeroOrPastTheCeiling() async throws {
    let stores = try await Self.stores()
    #expect(await Self.create(0, in: stores) == .amountNotPositive(0))
    #expect(await Self.create(Self.eurCeiling + 1, in: stores) == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(await Self.create(10_000_000_000, currency: "JPY", in: stores) == .amountAboveMaximum(maximumMinor: 9_999_999_999))
    #expect(await Self.create(10_000_000_000_000, currency: "KWD", in: stores) == .amountAboveMaximum(maximumMinor: 9_999_999_999_999))
    #expect(await Self.create(Self.eurCeiling, in: stores) == nil)
  }

  @Test func shouldRefuseATypedRateAboveSixWholeDigits() async throws {
    let stores = try await Self.stores()
    #expect(await Self.create(1_500, currency: "JPY", manualRate: "1000000", in: stores) == .rateAboveMaximum(MoneyReadsFixture.decimal("1000000")))
    #expect(await Self.create(1_500, currency: "JPY", manualRate: "999999.99999999", in: stores) == nil)
  }

  @Test func shouldBringADeletedExpenseBackAsItWasEvenAtZero() async throws {
    let stores = try await Self.stores([MoneyReadsFixture.expense(1, 0, "EUR", on: "2026-11-20")])
    _ = try await stores.main.write { transaction in try ExpenseEdits.delete(Self.id, issuer: Self.issuer(hour: 9), in: &transaction) }
    #expect(await Self.create(0, in: stores) == nil, "an undo of a deleted free or refunded expense is not a new one")
    #expect(await Self.create(Self.eurCeiling + 1, in: stores) != nil)
  }

  @Test func shouldRefuseAnEditToZeroOrPastTheCeilingButNotARefundNorAnUnchangedZero() async throws {
    let stores = try await Self.stores([MoneyReadsFixture.expense(1, 2_000, "EUR", on: "2026-11-20"), MoneyReadsFixture.expense(2, 0, "EUR", on: "2026-11-20")])
    #expect(
      await Self.refusal(in: stores) { transaction in try ExpenseEdits.update(Self.id, issuer: Self.issuer(), in: &transaction) { $0.amountMinor = 0 } }
        == .amountNotPositive(0))
    #expect(
      await Self.refusal(in: stores) { transaction in
        try ExpenseEdits.update(Self.id, issuer: Self.issuer(), in: &transaction) { $0.amountMinor = Self.eurCeiling + 1 }
      } == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: stores) { transaction in try ExpenseEdits.update(MoneyReadsFixture.id(2), issuer: Self.issuer(), in: &transaction) { $0.note = "Free" } }
        == nil, "a saved zero stays editable while its amount is unchanged")
    #expect(
      await Self.refusal(in: stores) { transaction in try ExpenseEdits.refund(Self.id, amount: .full, issuer: Self.issuer(hour: 13), in: &transaction) } == nil,
      "a full refund moves the amount to zero")
  }

  @Test func shouldRefuseAGoalTargetPastTheCeilingAndKeepRefusingZero() async throws {
    let stores = try await Self.stores([SavingsFixture.home()])
    let today = SavingsFixture.today
    #expect(
      await Self.refusal(in: stores) { transaction in _ = try GoalEdits.create(Self.goal(0), id: MoneyReadsFixture.id(1), today: today, in: &transaction) }
        == .goalTargetNotPositive(0))
    #expect(
      await Self.refusal(in: stores) { transaction in _ = try GoalEdits.create(Self.goal(Self.eurCeiling + 1), id: MoneyReadsFixture.id(1), today: today, in: &transaction) }
        == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: stores) { transaction in _ = try GoalEdits.create(Self.goal(Self.eurCeiling), id: MoneyReadsFixture.id(1), today: today, in: &transaction) } == nil)
  }

  @Test func shouldHoldABudgetLimitAndThresholdToTheCeilingButAllowZero() async throws {
    let stores = try await Self.stores()
    let today = MoneyReadsFixture.date("2026-11-21")
    #expect(
      await Self.refusal(in: stores) { transaction in
        _ = try BudgetEdits.create(Self.budget(limit: Self.eurCeiling + 1), id: MoneyReadsFixture.id(5), today: today, in: &transaction)
      }
        == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: stores) { transaction in
        _ = try BudgetEdits.create(Self.budget(limit: 1, oneOff: Self.eurCeiling + 1), id: MoneyReadsFixture.id(5), today: today, in: &transaction)
      } == .amountAboveMaximum(maximumMinor: Self.eurCeiling))
    #expect(
      await Self.refusal(in: stores) { transaction in _ = try BudgetEdits.create(Self.budget(limit: 0), id: MoneyReadsFixture.id(5), today: today, in: &transaction) } == nil)
  }
}
