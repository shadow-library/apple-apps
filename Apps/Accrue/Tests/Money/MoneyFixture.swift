import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

@MainActor
enum MoneyFixture {
  nonisolated static let euro = CurrencyCode("EUR")!
  nonisolated static let krone = CurrencyCode("NOK")!
  nonisolated static let yen = CurrencyCode("JPY")!
  nonisolated static let dinar = CurrencyCode("KWD")!
  nonisolated static let food = CategoryKey("food")!
  nonisolated static let transport = CategoryKey("transport")!
  nonisolated static let subs = CategoryKey("subs")!
  nonisolated static let uncategorised = CategoryKey("uncat")!
  nonisolated static let english = Locale(identifier: "en_US")
  nonisolated static let german = Locale(identifier: "de_DE")

  static func context(
    home: CurrencyCode? = euro, enabled: [CurrencyCode] = [euro, krone], budgetMinor: Int64? = nil, deviceZone: TimeZone = TestClock.utc, minute: Int = 720
  ) async throws -> AccrueScreenContext {
    let clock = TestClock(day: 0, minute: minute)
    let context = try AccrueScreenContext.inMemory(clock: clock.accrue(deviceZone: deviceZone))
    guard let home else { return context }
    let settings = AccountSettingsRecord(
      defaultCurrency: home, enabledCurrencies: enabled, monthlyBudget: budgetMinor.map { MoneyAmount(amountMinor: $0, currency: home) })
    try await context.writer.write { _, transaction in _ = try settings.create(in: &transaction) }
    return context
  }

  static func options(_ context: AccrueScreenContext) async throws -> MoneyOptions {
    try await MoneyOptions.load(context)
  }

  @discardableResult
  static func expense(
    _ context: AccrueScreenContext, _ amountMinor: Int64, _ currency: CurrencyCode = euro, on date: LocalDate = TestClock.day0, category: CategoryKey = food,
    note: String? = nil, merchant: String? = nil
  ) async throws -> ExpenseRecord {
    let expense = ExpenseRecord(
      id: UUID.v7(at: context.clock.now()), amountMinor: amountMinor, currency: currency, occurredOn: date, category: category, merchant: merchant, note: note,
      loggedAtMillis: AccrueClock.millis(context.clock.now()))
    guard amountMinor == 0 else {
      return try await context.writer.write { moment, transaction in try ExpenseEdits.create(expense, today: moment.today, in: &transaction) }
    }
    _ = try await context.writer.write { _, transaction in try expense.create(in: &transaction) }
    return expense
  }

  static func liveExpenses(_ context: AccrueScreenContext) async throws -> [ExpenseRecord] {
    try await expenseEntries(context).filter { !$0.isRemoved }.map(\.record)
  }

  static func setZone(_ context: AccrueScreenContext, _ identifier: String?) async throws {
    _ = try await context.writer.write { _, transaction in try AccountSettingsRecord.edit(AccrueKey.accountSettings.ref, in: &transaction) { $0.timeZone = identifier } }
  }

  static func expenseEntries(_ context: AccrueScreenContext) async throws -> [AccrueEntry<ExpenseRecord>] {
    try await context.store.read { transaction in try ExpenseRecord.listing(in: transaction).entries }
  }

  static func changeRecords(_ context: AccrueScreenContext) async throws -> [ExpenseChangeRecord] {
    try await context.store.read { transaction in try ExpenseChangeRecord.listing(in: transaction).entries.map(\.record) }
  }

  static func subscriptions(_ context: AccrueScreenContext) async throws -> [AccrueEntry<SubscriptionRecord>] {
    try await context.store.read { transaction in try SubscriptionRecord.listing(in: transaction).entries }
  }

  static func loaded<Value>(_ feed: MoneyFeed<Value>, _ what: String, where condition: @escaping (Value) -> Bool = { _ in true }) async throws -> Value {
    try await TestClock.until(what) { feed.state.value.map(condition) ?? false }
    return try #require(feed.state.value)
  }
}

extension MoneyPeriod {
  var standings: BudgetStandings? {
    guard case .current(let standings) = budgets else { return nil }
    return standings
  }
}
