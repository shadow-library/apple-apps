import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("Expense restore", TestTimeLimit.standard)
struct ExpenseRestoreTests {
  private struct Reading: Equatable {
    let expense: ExpenseRecord?
    let actions: [ExpenseHistoryAction]
    let instants: [Int64]
    let refunded: Int64?
    let latestRun: Int64?
  }

  private static let id = MoneyReadsFixture.id(1)

  private static func moment(hour: Int) -> EditMoment {
    MoneyReadsFixture.moment(on: MoneyReadsFixture.date("2026-11-21"), hour: hour)
  }

  private static func expense() -> ExpenseRecord {
    MoneyReadsFixture.expense(1, 19_000, "EUR", on: "2026-11-20", merchant: "Market Hall", note: "Weekly shop")
  }

  private static func reading(_ store: VaultStore) async throws -> Reading {
    try await store.read { transaction in
      let history = try ExpenseHistory.read(id, in: transaction)
      let book = try MoneyBook.load(from: transaction)
      return Reading(
        expense: history.expense.entry.flatMap { $0.isRemoved ? nil : $0.record }, actions: history.entries.map(\.action), instants: history.entries.map(\.instantMillis),
        refunded: book.refundedMinor[id], latestRun: book.latestRefundRunMinor[id])
    }
  }

  private static func edit(_ transaction: inout WriteTransaction) throws {
    try ExpenseEdits.update(id, at: moment(hour: 8), in: &transaction) { $0.category = MoneyReadsFixture.category("groceries") }
    try ExpenseEdits.refund(id, amount: .partial(1_000), at: moment(hour: 9), in: &transaction)
    try ExpenseEdits.update(id, at: moment(hour: 10), in: &transaction) { $0.merchant = "Market" }
    try ExpenseEdits.refund(id, amount: .partial(250), at: moment(hour: 11), in: &transaction)
  }

  private static func replicas(seed: UInt64) async throws -> CausalReplicas {
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: AccrueSchema.registry, seed: seed))
    _ = try await replicas.write(0) { transaction in
      try AccountSettingsRecord().create(in: &transaction)
      try MoneyReadsFixture.main().create(in: &transaction)
      try expense().create(in: &transaction)
      try edit(&transaction)
    }
    try await replicas.settle()
    return replicas
  }

  @Test func shouldBringBackAnExpenseWithItsRefundsAndHistoryHoweverOftenItIsDeleted() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), Self.expense()])
    try await store.write { transaction in try Self.edit(&transaction) }
    let before = try await Self.reading(store)
    #expect(before.refunded == 1_250 && before.latestRun == 1_250 && before.actions.count == 5)

    for _ in 0..<3 {
      let deleted = try await store.write { transaction in try ExpenseEdits.delete(Self.id, in: &transaction) }
      #expect(deleted.canRestore)
      #expect(try await FinanceFixture.heldWords(["Market", "Weekly"], in: store).isEmpty, "a deleted expense holds none of the owner's words")
      _ = try await store.write { transaction in try ExpenseEdits.restore(deleted, in: &transaction) }
      #expect(try await Self.reading(store) == before)
    }
  }

  @Test func shouldBringBackAFullyRefundedExpenseAsRefunded() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), Self.expense()])
    try await store.write { transaction in _ = try ExpenseEdits.refund(Self.id, amount: .full, at: Self.moment(hour: 9), in: &transaction) }
    let before = try await Self.reading(store)

    let deleted = try await store.write { transaction in try ExpenseEdits.delete(Self.id, in: &transaction) }
    _ = try await store.write { transaction in try ExpenseEdits.restore(deleted, in: &transaction) }

    #expect(try await Self.reading(store) == before)
    let row = try #require(try await MoneyReads.expenses(in: store, matching: ExpenseQuery()).rows.items.first)
    #expect(row.refund == .full)
  }

  @Test func shouldBringBackAConfirmedChargeWithItsCycle() async throws {
    let store = try AccrueStore.openInMemory()
    let subscription = try FinanceFixture.subscription(
      frequency: .monthly, billingDay: 20, anchorOn: MoneyReadsFixture.date("2026-11-20"), amountMinor: 1_099, currency: MoneyReadsFixture.currency("EUR"))
    let cycle = CycleConfirmation(subscription: subscription.id, billingDate: subscription.anchorOn)
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), subscription])
    let charge = try #require(try await store.write { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction) })
    let deleted = try await store.write { transaction in try ExpenseEdits.delete(charge.id, in: &transaction) }

    let restored = try await store.write { transaction in try ExpenseEdits.restore(deleted, in: &transaction) }

    #expect(restored == charge)
    #expect(try await FinanceFixture.ledger(in: store).expenses == [charge])
  }

  @Test func shouldKeepWhatAnotherDeviceChangedBetweenTheDeletionAndItsUndo() async throws {
    let replicas = try await Self.replicas(seed: 5)
    _ = try await replicas.write(1) { transaction in
      try ExpenseEdits.update(Self.id, at: Self.moment(hour: 12), in: &transaction) { expense in
        expense.note = "Shop for two"
        expense.occurredOn = MoneyReadsFixture.date("2026-11-19")
      }
      try ExpenseEdits.refund(Self.id, amount: .partial(50), at: Self.moment(hour: 13), in: &transaction)
    }
    await replicas.advanceClock(of: 0, by: .seconds(5))
    let deleted = try await replicas.write(0) { transaction in try ExpenseEdits.delete(Self.id, in: &transaction) }
    try await replicas.settle()

    _ = try await replicas.write(0) { transaction in try ExpenseEdits.restore(deleted, in: &transaction) }
    try await replicas.settle()

    let first = try await Self.reading(replicas.store(0))
    let expense = try #require(first.expense)
    #expect(expense.note == "Shop for two" && expense.merchant == "Market", "the other device's words, and the deleted ones it left alone")
    #expect(expense.occurredOn == MoneyReadsFixture.date("2026-11-19") && expense.amountMinor == 17_700)
    #expect(first.refunded == 1_300 && first.actions.count == 7, "both devices' refunds and edits")
    #expect(try await Self.reading(replicas.store(1)) == first)
  }

  @Test func shouldRefuseBringingBackAnExpenseWhoseReceiptWasPurged() async throws {
    let store = try AccrueStore.openInMemory()
    var expense = Self.expense()
    expense.receipt = MoneyReadsFixture.id(7)
    let receipt = ReceiptRecord(id: MoneyReadsFixture.id(7), blob: try #require(BlobName(String(repeating: "a", count: 64))), contentType: "image/jpeg", byteCount: 1)
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), receipt, expense])
    let deleted = try await store.write { transaction in try ExpenseEdits.delete(Self.id, in: &transaction) }

    #expect(!deleted.canRestore)
    await #expect(throws: StoreError.self) { try await store.write { transaction in _ = try ExpenseEdits.restore(deleted, in: &transaction) } }
  }

  @Test func shouldGiveASavedExpenseOneReceipt() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), Self.expense()])

    try await store.write { transaction in _ = try ExpenseEdits.attach(receipt: MoneyReadsFixture.id(7), to: Self.id, in: &transaction) }

    var expected = Self.expense()
    expected.receipt = MoneyReadsFixture.id(7)
    #expect(try await Self.reading(store).expense == expected)
    await #expect(throws: StoreError.self, "it keeps the one it has") {
      try await store.write { transaction in _ = try ExpenseEdits.attach(receipt: MoneyReadsFixture.id(8), to: Self.id, in: &transaction) }
    }
  }
}
