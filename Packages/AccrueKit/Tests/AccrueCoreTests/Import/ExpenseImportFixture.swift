import Foundation
import ShadowCore
import ShadowStore

@testable import AccrueCore

enum ExpenseImportFixture {
  static let today = MoneyReadsFixture.date("2026-11-21")
  static let moment = MoneyReadsFixture.moment(on: today)
  static let eur = MoneyReadsFixture.currency("EUR")
  static let usd = MoneyReadsFixture.currency("USD")
  static let gbp = MoneyReadsFixture.currency("GBP")

  /// `expenses` as the elements of the file's array, in JSON.
  static func data(_ expenses: String...) -> Data {
    Data(#"{"format":"com.shadow.apps.accrue.expenses","version":1,"expenses":[\#(expenses.joined(separator: ","))]}"#.utf8)
  }

  static func row(
    _ date: String = "2026-11-03", _ amount: String = "42.50", _ currency: String = "EUR", merchant: String? = nil, category: String? = nil, reference: String? = nil
  ) -> String {
    let members = [("date", date), ("amount", amount), ("currency", currency), ("merchant", merchant), ("category", category), ("reference", reference)]
    return "{" + members.compactMap { name, value in value.map { "\"\(name)\":\"\($0)\"" } }.joined(separator: ",") + "}"
  }

  static func file(_ expenses: String...) throws -> ExpenseImportFile {
    try ExpenseImportFile.read(
      Data(#"{"format":"com.shadow.apps.accrue.expenses","version":1,"expenses":[\#(expenses.joined(separator: ","))]}"#.utf8), today: today)
  }

  static func store(_ records: [any AccrueRecord] = [MoneyReadsFixture.main()]) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord()] + records)
    return store
  }

  @discardableResult
  static func apply(_ file: ExpenseImportFile, _ choices: ExpenseImportChoices = ExpenseImportChoices(), at moment: EditMoment = moment, in store: VaultStore) async throws
    -> ExpenseImportResult
  {
    try await store.write { transaction in try ExpenseImporter.apply(file, choices: choices, zone: "Europe/Oslo", at: moment, in: &transaction) }
  }

  static func undo(_ result: ExpenseImportResult, in store: VaultStore) async throws {
    try await store.write { transaction in try ExpenseImporter.undo(result, today: today, in: &transaction) }
  }

  static func expenses(in store: VaultStore) async throws -> [ExpenseRecord] {
    try await store.read { transaction in try ExpenseRecord.listing(in: transaction) }.entries.filter { !$0.isRemoved }.map(\.record).sorted { $0.occurredOn < $1.occurredOn }
  }

  static func budgets(in store: VaultStore) async throws -> Budgets {
    try await store.read { transaction in try Budgets.live(in: transaction) }
  }
}
