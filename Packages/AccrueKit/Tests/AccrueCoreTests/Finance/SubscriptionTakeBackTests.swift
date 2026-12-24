import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("Taking back a confirmed charge", TestTimeLimit.standard)
struct SubscriptionTakeBackTests {
  private static let due = MoneyReadsFixture.date("2026-11-20")
  private static let today = MoneyReadsFixture.date("2026-11-21")
  private static let moment = MoneyReadsFixture.moment(on: today)

  private static func subscription() throws -> SubscriptionRecord {
    try FinanceFixture.subscription(frequency: .weekly, billingDay: 1, anchorOn: due, amountMinor: 999, currency: MoneyReadsFixture.currency("EUR"))
  }

  private static func cycle() throws -> CycleConfirmation {
    CycleConfirmation(subscription: try subscription().id, billingDate: due)
  }

  private static func store() async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main(), try subscription()])
    return store
  }

  private static func confirm(in store: VaultStore) async throws -> ExpenseRecord? {
    let cycle = try cycle()
    return try await store.write { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction) }
  }

  private static func takeBackRefusal(in store: VaultStore) async throws -> FinanceError? {
    let cycle = try cycle()
    do {
      try await store.write { transaction in try SubscriptionCycles.takeBack(cycle, in: &transaction) }
      return nil
    } catch {
      guard case .aborted(let inner as FinanceError) = error else { throw error }
      return inner
    }
  }

  private static func nextDue(in store: VaultStore) async throws -> LocalDate? {
    try await MoneyReads.subscriptions(in: store, today: today).items.first?.nextDue
  }

  @Test func shouldMakeTheCycleDueAgainAndConfirmableHoweverOften() async throws {
    let store = try await Self.store()
    for _ in 0..<3 {
      let charge = try #require(try await Self.confirm(in: store))
      #expect(charge.amountMinor == 999 && charge.occurredOn == Self.due)
      #expect(try await Self.nextDue(in: store) == MoneyReadsFixture.date("2026-11-27"))
      #expect(try await Self.confirm(in: store) == nil, "a confirmed cycle is not confirmed twice")

      #expect(try await Self.takeBackRefusal(in: store) == nil)

      #expect(try await Self.nextDue(in: store) == Self.due)
      #expect(try await FinanceFixture.ledger(in: store).expenses.isEmpty)
    }
  }

  @Test func shouldKeepAChargeTheOwnerHasTouchedSince() async throws {
    let changes: [@Sendable (UUID, inout WriteTransaction) throws -> Void] = [
      { id, transaction in try ExpenseEdits.update(id, at: Self.moment, in: &transaction) { $0.note = "Shared" } },
      { id, transaction in try ExpenseEdits.refund(id, amount: .partial(100), at: Self.moment, in: &transaction) },
      { id, transaction in try ExpenseEdits.delete(id, in: &transaction) },
      { id, transaction in try ExpenseEdits.attach(receipt: MoneyReadsFixture.id(7), to: id, in: &transaction) },
      { id, transaction in
        try ExpenseEdits.update(id, at: Self.moment, in: &transaction) { $0.amountMinor = 500 }
        try ExpenseEdits.update(id, at: Self.moment, in: &transaction) { $0.amountMinor = 999 }
      },
    ]
    for change in changes {
      let store = try await Self.store()
      let charge = try #require(try await Self.confirm(in: store))
      try await store.write { transaction in try change(charge.id, &transaction) }
      #expect(try await Self.takeBackRefusal(in: store) == .chargeChanged(charge.id))
      #expect(try await Self.nextDue(in: store) == MoneyReadsFixture.date("2026-11-27"))
    }
  }

  @Test func shouldRefuseTakingBackACycleNeverConfirmed() async throws {
    let store = try await Self.store()
    #expect(try await Self.takeBackRefusal(in: store) == .chargeChanged(SubscriptionCycles.expenseID(for: try Self.cycle())))
  }

  private static func replicas() async throws -> CausalReplicas {
    let subscription = try subscription()
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: AccrueSchema.registry, seed: 3))
    _ = try await replicas.write(0) { transaction in
      try AccountSettingsRecord().create(in: &transaction)
      try MoneyReadsFixture.main().create(in: &transaction)
      try subscription.create(in: &transaction)
    }
    try await replicas.settle()
    return replicas
  }

  @Test func shouldKeepAnotherDevicesEditThatArrivedBeforeTheUndo() async throws {
    let replicas = try await Self.replicas()
    let cycle = try Self.cycle()
    let charge = try #require(try await replicas.write(0) { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction) })
    try await replicas.settle()
    _ = try await replicas.write(1) { transaction in try ExpenseEdits.update(charge.id, at: Self.moment, in: &transaction) { $0.amountMinor = 1_099 } }
    try await replicas.settle()

    #expect(try await Self.takeBackRefusal(in: replicas.store(0)) == .chargeChanged(charge.id))
    #expect(try await FinanceFixture.ledger(in: replicas.store(0)).expenses.map(\.amountMinor) == [1_099])
  }

  @Test func shouldSettleOnOneChargeWhenAnotherDeviceConfirmedTheSameCycleMeanwhile() async throws {
    let replicas = try await Self.replicas()
    let cycle = try Self.cycle()
    for index in 0..<2 { _ = try await replicas.write(index) { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction) } }
    _ = try await replicas.write(0) { transaction in try SubscriptionCycles.takeBack(cycle, in: &transaction) }
    try await replicas.settle()
    for index in 0..<2 { #expect(try await FinanceFixture.ledger(in: replicas.store(index)).expenses.isEmpty, "taken back on both") }

    for index in 0..<2 { _ = try await replicas.write(index) { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 2, in: &transaction) } }
    try await replicas.settle()
    for index in 0..<2 { #expect(try await FinanceFixture.ledger(in: replicas.store(index)).expenses.count == 1, "both devices write the same second attempt") }
  }
}
