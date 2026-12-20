import AccrueCore
import Foundation
import ShadowCore
import ShadowStore

enum FinanceFixture {
  static let today = LocalDate(year: 2026, month: 11, day: 21) ?? .earliest

  static func expenseID(_ number: Int) -> UUID {
    AccrueStoreFixture.uuid(String(format: "0190f3a0-0000-7000-8000-%012x", 0xE000 + number))
  }

  static let subscriptionID = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-00000000d001")

  static func expense(
    _ number: Int, amountMinor: Int64, currency: CurrencyCode, on date: LocalDate, loggedAtMillis: Int64 = 1_763_600_000_000
  ) throws -> ExpenseRecord {
    ExpenseRecord(
      id: expenseID(number), amountMinor: amountMinor, currency: currency, occurredOn: date, category: try AccrueStoreFixture.category("food"),
      loggedAtMillis: loggedAtMillis)
  }

  static func subscription(
    frequency: SubscriptionFrequency, billingDay: Int, customIntervalDays: Int? = nil, anchorOn: LocalDate, amountMinor: Int64, currency: CurrencyCode
  ) throws -> SubscriptionRecord {
    SubscriptionRecord(
      id: subscriptionID, name: "Gym", note: "Plan", amountMinor: amountMinor, currency: currency, frequency: .known(frequency), customIntervalDays: customIntervalDays,
      billingDay: billingDay, anchorOn: anchorOn, category: try AccrueStoreFixture.category("subs"))
  }

  static func ledger(in store: VaultStore) async throws -> FinanceLedger {
    try await store.read { transaction in try FinanceLedger.load(from: transaction) }
  }

  /// The words of `words` that any stored expense or expense change record still holds, in any field, null-cleared ones aside.
  static func heldWords(_ words: [String], in store: VaultStore) async throws -> [String] {
    let stored = try await store.read { transaction in
      var values = [JSONValue]()
      for kind in [ExpenseRecord.kind, ExpenseChangeRecord.kind] {
        for (_, state) in try transaction.states(ofKind: kind.entityKind, scope: .vault) {
          switch state {
          case .record(let record): values += record.fields.values.map(\.value)
          case .appended(let appended): values.append(.object(appended.item))
          case .revisioned(let document): values += document.fields.values.map(\.value)
          case .purged: continue
          }
        }
      }
      return values.map { String(decoding: CanonicalJSON.encode($0), as: UTF8.self) }
    }
    return words.filter { word in stored.contains { $0.contains(word) } }
  }
}
