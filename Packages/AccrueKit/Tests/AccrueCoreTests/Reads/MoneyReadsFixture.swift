import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

enum MoneyReadsFixture {
  static func date(_ text: String) -> LocalDate {
    guard let date = LocalDate(isoString: text) else { preconditionFailure("\(text) is a date") }
    return date
  }

  static func currency(_ text: String) -> CurrencyCode {
    guard let code = CurrencyCode(text) else { preconditionFailure("\(text) is a currency code") }
    return code
  }

  static func category(_ text: String) -> CategoryKey {
    guard let key = CategoryKey(text) else { preconditionFailure("\(text) is a category key") }
    return key
  }

  static func id(_ number: Int) -> UUID {
    AccrueStoreFixture.uuid(String(format: "0190f3a0-0000-7000-8000-%012x", 0xA000 + number))
  }

  /// Midday UTC of `date`, in milliseconds.
  static func millis(_ date: LocalDate, hour: Int = 12) -> Int64 {
    Int64(date.daysSinceEpoch) * 86_400_000 + Int64(hour) * 3_600_000
  }

  static func wallClock(_ date: LocalDate, hour: Int = 12) -> @Sendable () -> Date {
    let instant = Date(timeIntervalSince1970: TimeInterval(millis(date, hour: hour)) / 1000)
    return { instant }
  }

  static func moment(on date: LocalDate, hour: Int = 12) -> EditMoment {
    EditMoment(instantMillis: millis(date, hour: hour), today: date)
  }

  static func write(_ store: VaultStore, _ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async throws {
    try await store.write { transaction in try body(&transaction) }
  }

  /// The id every device gives its first monthly budget in euros, the one most tests spend from.
  static let mainID = BudgetRecord.monthlyID(for: currency("EUR"))

  static func main(limitMinor: Int64? = nil, createdOn: String = "2026-01-01") -> BudgetRecord {
    BudgetRecord(id: mainID, currency: currency("EUR"), limitMinor: limitMinor, period: .monthly, createdOn: date(createdOn))
  }

  static func monthly(_ code: String, createdOn: String = "2026-01-02") -> BudgetRecord {
    BudgetRecord(id: BudgetRecord.monthlyID(for: currency(code)), currency: currency(code), period: .monthly, createdOn: date(createdOn))
  }

  static func expense(
    _ number: Int, _ amountMinor: Int64, _ currency: String, on date: String, category: String = "food", merchant: String? = nil, note: String? = nil,
    loggedAt hour: Int = 12
  ) -> ExpenseRecord {
    ExpenseRecord(
      id: id(number), amountMinor: amountMinor, currency: self.currency(currency), occurredOn: self.date(date), category: self.category(category), merchant: merchant,
      note: note, loggedAtMillis: millis(self.date(date), hour: hour))
  }

  /// Seeds `store` with records through their typed writes.
  static func seed(_ store: VaultStore, _ records: [any AccrueRecord]) async throws {
    try await store.write { transaction in
      for record in records { try record.create(in: &transaction) }
    }
  }

  static func first<Value: Sendable>(_ stream: AsyncThrowingStream<Value, any Error>, after skip: Int = 0) async throws -> Value {
    var iterator = stream.makeAsyncIterator()
    for _ in 0..<skip { _ = try await iterator.next() }
    guard let value = try await iterator.next() else { throw AccrueFixtureError(description: "the stream finished without a value") }
    return value
  }
}
