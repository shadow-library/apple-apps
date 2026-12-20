import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Subscription edits", TestTimeLimit.quick)
struct SubscriptionEditsTests {
  private static let id = AccrueStoreFixture.subscription

  private static func films(
    amountMinor: Int64 = 1_499, frequency: StoredChoice<SubscriptionFrequency> = .known(.monthly), customIntervalDays: Int? = nil, billingDay: Int = 24, currency: String = "EUR"
  ) -> SubscriptionRecord {
    SubscriptionRecord(
      id: id, name: "Films", note: "shared upstairs", amountMinor: amountMinor, currency: MoneyReadsFixture.currency(currency), frequency: frequency,
      customIntervalDays: customIntervalDays, billingDay: billingDay, anchorOn: MoneyReadsFixture.date("2026-11-24"), category: MoneyReadsFixture.category("subs"))
  }

  private static func store(_ records: [any AccrueRecord] = []) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main()] + records)
    return store
  }

  private static func entry(in store: VaultStore) async throws -> AccrueEntry<SubscriptionRecord>? {
    try await store.read { transaction in try SubscriptionRecord.read(id: id, in: transaction) }.entry
  }

  private static func logged(in store: VaultStore) async throws -> Int {
    try await store.pendingChanges(limit: Int.max).count
  }

  private static func refusal(in store: VaultStore, _ write: @escaping @Sendable (inout WriteTransaction) throws -> Void) async throws -> FinanceError? {
    do {
      try await store.write(write)
      return nil
    } catch {
      guard case .aborted(let inner as FinanceError) = error else { throw error }
      return inner
    }
  }

  @Test func shouldWriteANewSubscription() async throws {
    let store = try await Self.store()
    try await store.write { transaction in try SubscriptionEdits.create(Self.films(), in: &transaction) }
    let entry = try #require(try await Self.entry(in: store))
    #expect(entry.record == Self.films() && !entry.isRemoved)
  }

  @Test func shouldRefuseTermsThatCannotBillAndAmountsThatAreNoCharge() async throws {
    let store = try await Self.store()
    let before = try await Self.logged(in: store)
    let refused: [(SubscriptionRecord, FinanceError)] = [
      (Self.films(billingDay: 0), .billingDayOutOfRange(0)), (Self.films(billingDay: 32), .billingDayOutOfRange(32)),
      (Self.films(frequency: .known(.custom), customIntervalDays: 0), .customIntervalNotPositive(0)),
      (Self.films(frequency: .unknown("fortnightly")), .unknownFrequency("fortnightly")),
    ]
    for (subscription, error) in refused {
      #expect(try await Self.refusal(in: store) { transaction in try SubscriptionEdits.create(subscription, in: &transaction) } == error)
    }
    for amount: Int64 in [0, -1, .max] {
      let error = try await Self.refusal(in: store) { transaction in try SubscriptionEdits.create(Self.films(amountMinor: amount), in: &transaction) }
      #expect(error != nil, "\(amount) is no charge")
    }
    #expect(try await Self.logged(in: store) == before)
    #expect(try await Self.entry(in: store) == nil)
  }

  @Test func shouldWriteOnlyWhatAnEditMovesAndCheckTheResult() async throws {
    let store = try await Self.store([Self.films()])
    let before = try await Self.logged(in: store)
    #expect(try await store.write { transaction in try SubscriptionEdits.update(Self.id, in: &transaction) { $0.name = "Films" } } == false)
    #expect(try await Self.logged(in: store) == before, "an edit that moves nothing writes nothing")

    try await store.write { transaction in
      let moved = try SubscriptionEdits.update(Self.id, in: &transaction) { subscription in
        subscription.amountMinor = 1_799
        subscription.reminderEnabled = true
      }
      #expect(moved)
    }
    var expected = Self.films(amountMinor: 1_799)
    expected.reminderEnabled = true
    #expect(try await Self.entry(in: store)?.record == expected)

    let error = try await Self.refusal(in: store) { transaction in try SubscriptionEdits.update(Self.id, in: &transaction) { $0.billingDay = 40 } }
    #expect(error == .billingDayOutOfRange(40))
    #expect(try await Self.refusal(in: store) { transaction in try SubscriptionEdits.update(Self.id, in: &transaction) { $0.amountMinor = 0 } } != nil)
    #expect(try await Self.entry(in: store)?.record == expected)
  }

  @Test func shouldLetAnAmountFromBeforeTheLimitsStayWhileAnotherFieldIsEdited() async throws {
    let store = try await Self.store([Self.films(amountMinor: 0)])
    try await store.write { transaction in try SubscriptionEdits.update(Self.id, in: &transaction) { $0.name = "Cinema" } }
    #expect(try await Self.entry(in: store)?.record.name == "Cinema")
  }

  @Test func shouldDeleteWithItsNoteAndKeepTheConfirmedCyclesExpenses() async throws {
    let store = try await Self.store([Self.films()])
    let cycle = CycleConfirmation(subscription: Self.id, billingDate: MoneyReadsFixture.date("2026-11-24"))
    try await store.write { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction) }

    try await store.write { transaction in try SubscriptionEdits.delete(Self.id, in: &transaction) }

    let entry = try #require(try await Self.entry(in: store))
    #expect(entry.isRemoved && entry.record.note == nil)
    let expense = try await store.read { transaction in try ExpenseRecord.read(id: SubscriptionCycles.expenseID(for: cycle), in: transaction) }.entry
    #expect(expense?.isRemoved == false && expense?.record.amountMinor == 1_499)

    let missing = AccrueStoreFixture.budget
    #expect(try await Self.refusal(in: store) { transaction in try SubscriptionEdits.delete(Self.id, in: &transaction) } == .subscriptionAbsent(Self.id))
    #expect(try await Self.refusal(in: store) { transaction in try SubscriptionEdits.update(Self.id, in: &transaction) { $0.name = "x" } } == .subscriptionAbsent(Self.id))
    #expect(try await Self.refusal(in: store) { transaction in try SubscriptionEdits.delete(missing, in: &transaction) } == .subscriptionAbsent(missing))
  }

  @Test func shouldKeepASubscriptionInACurrencyWithAMonthlyBudget() async throws {
    let usd = MoneyReadsFixture.currency("USD")
    let trip = BudgetStandingsFixture.trip(1, usd, limitMinor: 100, from: "2026-11-01", through: "2026-11-30")
    let store = try await Self.store([trip])
    #expect(try await Self.refusal(in: store) { transaction in try SubscriptionEdits.create(Self.films(currency: "USD"), in: &transaction) } == .currencyNotBudgeted(usd))
    try await store.write { transaction in try SubscriptionEdits.create(Self.films(), in: &transaction) }
    #expect(
      try await Self.refusal(in: store) { transaction in try SubscriptionEdits.update(Self.id, in: &transaction) { $0.currency = usd } } == .currencyNotBudgeted(usd),
      "a trip is not enough for a charge that runs all year")
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.monthly("USD")])
    try await store.write { transaction in try SubscriptionEdits.update(Self.id, in: &transaction) { $0.currency = usd } }
    #expect(try await Self.entry(in: store)?.record.currency == usd)
  }

  @Test func shouldRefuseConfirmingACycleOnceItsCurrencyHasNoMonthlyBudget() async throws {
    let store = try await Self.store([Self.films()])
    let cycle = CycleConfirmation(subscription: Self.id, billingDate: MoneyReadsFixture.date("2026-11-24"))
    try await store.write { transaction in
      _ = try BudgetEdits.delete(MoneyReadsFixture.mainID, today: MoneyReadsFixture.date("2026-11-24"), in: &transaction)
      let renamed = try SubscriptionEdits.update(Self.id, in: &transaction) { $0.name = "Cinema" }
      #expect(renamed, "an edit that leaves the currency alone is still allowed")
    }
    let refused = try await Self.refusal(in: store) { transaction in try SubscriptionCycles.confirm(cycle, loggedAtMillis: 1, in: &transaction) }
    #expect(refused == .currencyNotBudgeted(MoneyReadsFixture.currency("EUR")))
  }
}
