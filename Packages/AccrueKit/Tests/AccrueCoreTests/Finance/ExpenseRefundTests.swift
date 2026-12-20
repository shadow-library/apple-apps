import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("Expense refunds", TestTimeLimit.standard)
struct ExpenseRefundTests {
  private static let id = MoneyReadsFixture.id(1)

  private static func moment(hour: Int = 12) -> EditMoment {
    MoneyReadsFixture.moment(on: MoneyReadsFixture.date("2026-11-21"), hour: hour)
  }

  private static func store(amountMinor: Int64 = 2_000, fromSavingsMinor: Int64? = nil) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    var expense = MoneyReadsFixture.expense(1, amountMinor, "EUR", on: "2026-11-20", merchant: "Café", note: "Lunch")
    expense.fromSavingsMinor = fromSavingsMinor
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), expense])
    return store
  }

  private static func refund(_ amount: RefundAmount, in store: VaultStore, hour: Int = 12) async throws {
    _ = try await store.write { transaction in try ExpenseEdits.refund(id, amount: amount, at: moment(hour: hour), in: &transaction) }
  }

  private static func refusal(
    in store: VaultStore, _ body: @escaping @Sendable (inout WriteTransaction) throws -> Void
  ) async -> FinanceError? {
    do {
      try await store.write { transaction in try body(&transaction) }
      return nil
    } catch {
      guard case .aborted(let inner as FinanceError) = error else { return nil }
      return inner
    }
  }

  private static func refusal(_ amount: RefundAmount, in store: VaultStore) async -> FinanceError? {
    await refusal(in: store) { transaction in try ExpenseEdits.refund(id, amount: amount, at: moment(), in: &transaction) }
  }

  private static func expense(in store: VaultStore) async throws -> ExpenseRecord {
    try #require(try await store.read { transaction in try ExpenseRecord.read(id: id, in: transaction) }.entry?.record)
  }

  @Test func shouldMoveTheAmountToZeroOnAFullRefundAndKeepTheRecord() async throws {
    let store = try await Self.store()
    try await Self.refund(.full, in: store)
    let expense = try await Self.expense(in: store)
    #expect(expense.amountMinor == 0)
    #expect(expense.note == "Lunch" && expense.merchant == "Café", "a refund keeps the record's words")
    let history = try await MoneyReads.history(of: Self.id, in: store)
    #expect(history.entries.map(\.action) == [.refunded(from: 2_000, to: 0, changes: [.amount(from: 2_000, to: 0)]), .created])
  }

  @Test func shouldTakeThePartialAmountOffAndRefundTheRestLater() async throws {
    let store = try await Self.store()
    try await Self.refund(.partial(500), in: store, hour: 9)
    #expect(try await Self.expense(in: store).amountMinor == 1_500)
    try await Self.refund(.partial(1_500), in: store, hour: 10)
    #expect(try await Self.expense(in: store).amountMinor == 0, "a partial refund of what is left is a full one")
    let history = try await MoneyReads.history(of: Self.id, in: store)
    #expect(
      history.entries.map(\.action) == [
        .refunded(from: 1_500, to: 0, changes: [.amount(from: 1_500, to: 0)]), .refunded(from: 2_000, to: 1_500, changes: [.amount(from: 2_000, to: 1_500)]),
        .created,
      ])
  }

  @Test func shouldRefuseEveryRefundThatCannotBeApplied() async throws {
    let store = try await Self.store()
    guard case .refundExceedsAmount(refund: 2_001, amount: 2_000)? = await Self.refusal(.partial(2_001), in: store) else {
      Issue.record("a refund above the amount is refused")
      return
    }
    guard case .refundNotPositive(0)? = await Self.refusal(.partial(0), in: store) else {
      Issue.record("a refund of zero is refused")
      return
    }
    guard case .refundNotPositive(-5)? = await Self.refusal(.partial(-5), in: store) else {
      Issue.record("a negative refund is refused")
      return
    }
    #expect(try await Self.expense(in: store).amountMinor == 2_000, "a refusal writes nothing")
    #expect(try await MoneyReads.history(of: Self.id, in: store).entries.map(\.action) == [.created])

    try await Self.refund(.full, in: store)
    for amount in [RefundAmount.full, .partial(1), .partial(0)] {
      guard case .nothingToRefund(Self.id)? = await Self.refusal(amount, in: store) else {
        Issue.record("\(amount) on a refunded expense is refused")
        return
      }
    }
    #expect(try await MoneyReads.history(of: Self.id, in: store).entries.count == 2)
  }

  @Test func shouldRefuseARefundOfAnExpenseThatIsAbsentOrDeleted() async throws {
    let store = try await Self.store()
    let missing = await Self.refusal(in: store) { transaction in
      try ExpenseEdits.refund(MoneyReadsFixture.id(9), amount: .full, at: Self.moment(), in: &transaction)
    }
    guard case .expenseAbsent(MoneyReadsFixture.id(9))? = missing else {
      Issue.record("an unknown expense is absent, not \(String(describing: missing))")
      return
    }
    _ = try await store.write { transaction in try ExpenseEdits.delete(Self.id, in: &transaction) }
    guard case .expenseAbsent(Self.id)? = await Self.refusal(.full, in: store) else {
      Issue.record("a deleted expense is absent to a refund")
      return
    }
  }

  @Test func shouldReturnWhatNoLongerFitsFromSavingsToSavings() async throws {
    let store = try await Self.store(amountMinor: 2_000, fromSavingsMinor: 1_500)
    try await Self.refund(.partial(300), in: store, hour: 9)
    #expect(try await Self.expense(in: store).fromSavingsMinor == 1_500, "a draw that still fits stays")
    try await Self.refund(.partial(500), in: store, hour: 10)
    let clamped = try await Self.expense(in: store)
    #expect(clamped.amountMinor == 1_200 && clamped.fromSavingsMinor == 1_200, "the draw never exceeds the amount")
    try await Self.refund(.full, in: store, hour: 11)
    #expect(try await Self.expense(in: store).fromSavingsMinor == nil, "a full refund draws nothing from savings")
    let history = try await MoneyReads.history(of: Self.id, in: store)
    #expect(
      history.entries.first?.action == .refunded(from: 1_200, to: 0, changes: [.amount(from: 1_200, to: 0), .fromSavings(from: 1_200, to: nil)]))
    #expect(
      history.entries.dropLast().last?.action == .refunded(from: 2_000, to: 1_700, changes: [.amount(from: 2_000, to: 1_700)]), "an edit that moves no draw records no draw")
  }

  @Test func shouldLeaveAnExpenseWithoutASavingsDrawWithoutOne() async throws {
    let store = try await Self.store()
    try await Self.refund(.partial(100), in: store)
    #expect(try await Self.expense(in: store).fromSavingsMinor == nil)
  }

  private static func state(of id: UUID, in store: VaultStore) async throws -> ExpenseRefundState? {
    let listing = try await MoneyReads.expenses(in: store, matching: ExpenseQuery())
    return try #require(listing.rows.items.first { $0.expense.id == id }).refund
  }

  @Test func shouldListFullAndPartialRefundsAndLeaveOtherExpensesUnmarked() async throws {
    let store = try await Self.store()
    let other = MoneyReadsFixture.id(2)
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.expense(2, 800, "EUR", on: "2026-11-19")])
    #expect(try await Self.state(of: Self.id, in: store) == nil)
    #expect(try await Self.state(of: other, in: store) == nil)
    try await Self.refund(.partial(500), in: store, hour: 9)
    try await Self.refund(.partial(700), in: store, hour: 10)
    #expect(try await Self.state(of: Self.id, in: store) == .partial(refundedMinor: 1_200), "the total of the refunds")
    try await Self.refund(.full, in: store, hour: 11)
    #expect(try await Self.state(of: Self.id, in: store) == .full)
    #expect(try await Self.state(of: other, in: store) == nil)
  }

  @Test func shouldNotListAZeroAmountExpenseThatWasNeverRefundedAsRefunded() async throws {
    let store = try AccrueStore.openInMemory()
    let eur = try AccrueStoreFixture.currency("EUR")
    let anchor = try AccrueStoreFixture.date("2026-01-31")
    let trial = try FinanceFixture.subscription(frequency: .monthly, billingDay: 31, anchorOn: anchor, amountMinor: 0, currency: eur)
    let cycle = CycleConfirmation(subscription: trial.id, billingDate: anchor)
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), MoneyReadsFixture.expense(1, 0, "EUR", on: "2026-11-20"), trial])
    _ = try await store.write { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction) }
    let listing = try await MoneyReads.expenses(in: store, matching: ExpenseQuery())
    #expect(listing.rows.items.count == 2 && listing.rows.items.allSatisfy { $0.refund == nil && $0.expense.amountMinor == 0 })
    guard case .nothingToRefund(Self.id)? = await Self.refusal(.full, in: store) else {
      Issue.record("a zero-amount expense has nothing to refund")
      return
    }
  }

  private static func latestRun(_ id: UUID, in store: VaultStore) async throws -> Int64? {
    try await store.read { transaction in try MoneyBook.load(from: transaction).latestRefundRunMinor[id] }
  }

  @Test func shouldKeepTheRefundWhenALaterEditMovesTheAmountAgain() async throws {
    let store = try await Self.store()
    try await Self.refund(.partial(500), in: store, hour: 9)
    #expect(try await Self.latestRun(Self.id, in: store) == 500)
    _ = try await store.write { transaction in try ExpenseEdits.update(Self.id, at: Self.moment(hour: 10), in: &transaction) { $0.note = "Dinner" } }
    #expect(try await Self.state(of: Self.id, in: store) == .partial(refundedMinor: 500), "an edit that leaves the amount alone keeps the refund")
    #expect(try await Self.latestRun(Self.id, in: store) == 500)
    _ = try await store.write { transaction in try ExpenseEdits.update(Self.id, at: Self.moment(hour: 11), in: &transaction) { $0.amountMinor = 900 } }
    #expect(try await Self.state(of: Self.id, in: store) == .partial(refundedMinor: 500), "the refund recorded stays after the owner sets another amount")
    #expect(try await Self.latestRun(Self.id, in: store) == nil, "the amount no longer follows the refund")
    #expect(try await Self.expense(in: store).amountMinor == 900)
  }

  @Test func shouldTotalEveryRefundAcrossAnEditBetweenThem() async throws {
    let store = try await Self.store()
    try await Self.refund(.partial(500), in: store, hour: 9)
    _ = try await store.write { transaction in try ExpenseEdits.update(Self.id, at: Self.moment(hour: 10), in: &transaction) { $0.amountMinor = 900 } }
    try await Self.refund(.partial(100), in: store, hour: 12)
    #expect(try await Self.state(of: Self.id, in: store) == .partial(refundedMinor: 600), "both refunds count")
    #expect(try await Self.latestRun(Self.id, in: store) == 100, "only the refunds since the edit are the last run")
    try await Self.refund(.full, in: store, hour: 13)
    #expect(try await Self.state(of: Self.id, in: store) == .full)
  }

  @Test func shouldKeepAFullRefundAfterTheAmountIsEditedAboveZero() async throws {
    let store = try await Self.store()
    try await Self.refund(.full, in: store, hour: 9)
    _ = try await store.write { transaction in try ExpenseEdits.update(Self.id, at: Self.moment(hour: 10), in: &transaction) { $0.amountMinor = 700 } }
    #expect(try await Self.state(of: Self.id, in: store) == .partial(refundedMinor: 2_000))
  }

  @Test func shouldListTheRefundAgainstTheAmountTheMergeKeepsWhenADeviceClockRunsBehind() async throws {
    let store = try await Self.store()
    _ = try await store.write { transaction in try ExpenseEdits.update(Self.id, at: Self.moment(hour: 12), in: &transaction) { $0.amountMinor = 900 } }
    try await Self.refund(.partial(100), in: store, hour: 8)
    #expect(try await Self.expense(in: store).amountMinor == 800)
    #expect(try await Self.state(of: Self.id, in: store) == .partial(refundedMinor: 100))
  }

  @Test func shouldKeepNoChangeRecordOrHistoryOfARefundAfterTheExpenseIsDeleted() async throws {
    let store = try await Self.store()
    try await Self.refund(.partial(500), in: store, hour: 9)
    _ = try await store.write { transaction in try ExpenseEdits.delete(Self.id, in: &transaction) }
    let changes = try await store.read { transaction in try ExpenseChangeRecord.listing(in: transaction).entries.count }
    #expect(changes == 0, "the deletion purges the refund's change record")
    let history = try await MoneyReads.history(of: Self.id, in: store)
    #expect(history.entries.map(\.action) == [], "a deleted expense keeps no history")
  }

  @Test func shouldShowTheRefundInTheHistoryOfAnotherReplica() async throws {
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: AccrueSchema.registry, seed: 7))
    let moment = MoneyReadsFixture.moment(on: FinanceFixture.today)
    _ = try await replicas.write(0) { transaction in
      try AccountSettingsRecord().create(in: &transaction)
      try MoneyReadsFixture.main().create(in: &transaction)
      try MoneyReadsFixture.expense(1, 2_000, "EUR", on: "2026-11-20").create(in: &transaction)
    }
    try await replicas.settle()
    _ = try await replicas.write(0) { transaction in try ExpenseEdits.refund(Self.id, amount: .partial(750), at: moment, in: &transaction) }
    try await replicas.settle()
    let history = try await replicas.store(1).read { transaction in try ExpenseHistory.read(Self.id, in: transaction) }
    #expect(history.entries.map(\.action) == [.refunded(from: 2_000, to: 1_250, changes: [.amount(from: 2_000, to: 1_250)]), .created])
    #expect(history.expense.entry?.record.amountMinor == 1_250)
  }

  @Test func shouldKeepARefundOfACycleExpenseWhenLaggingDevicesConfirmTheCycleLater() async throws {
    let eur = try AccrueStoreFixture.currency("EUR")
    let anchor = try AccrueStoreFixture.date("2026-01-31")
    let subscription = try FinanceFixture.subscription(frequency: .monthly, billingDay: 31, anchorOn: anchor, amountMinor: 1_999, currency: eur)
    let cycle = CycleConfirmation(subscription: subscription.id, billingDate: anchor)
    let id = SubscriptionCycles.expenseID(for: cycle)
    let moment = MoneyReadsFixture.moment(on: FinanceFixture.today)
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 3, registry: AccrueSchema.registry, seed: 11))
    _ = try await replicas.write(0) { transaction in
      try AccountSettingsRecord().create(in: &transaction)
      try MoneyReadsFixture.main().create(in: &transaction)
      try subscription.create(in: &transaction)
    }
    try await replicas.settle()
    _ = try await replicas.write(0) { transaction in
      _ = try #require(try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction))
      try ExpenseEdits.refund(id, amount: .partial(500), at: moment, in: &transaction)
    }
    for lagging in 1..<3 {
      await replicas.advanceClock(of: lagging, by: .milliseconds(1_000 * lagging))
      _ = try await replicas.write(lagging) { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: Int64(1 + lagging), in: &transaction) }
    }
    try await replicas.settle()
    for index in 0..<3 {
      let history = try await replicas.store(index).read { transaction in try ExpenseHistory.read(id, in: transaction) }
      #expect(history.expense.entry?.record.amountMinor == 1_499, "replica \(index) keeps the refunded amount")
      #expect(history.entries.map(\.action).contains(.refunded(from: 1_999, to: 1_499, changes: [.amount(from: 1_999, to: 1_499)])), "replica \(index) keeps the refund's history")
    }
  }
}
