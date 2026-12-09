import Foundation
import ShadowStore

@testable import MemoirCore

enum ExpensePresetFixture {
  static let food = MoneyReadsFixture.category("food")

  static func id(_ number: Int) -> UUID {
    MemoirStoreFixture.uuid(String(format: "0190f3a0-0000-7000-8000-%012x", 0xE100 + number))
  }

  static func preset(
    _ number: Int, rank: String, currency: String = "EUR", category: String = "food", unitMinor: Int64 = 650, merchant: String? = nil,
    tap: ExpensePresetTap = .logNow
  ) -> ExpensePresetRecord {
    guard let rank = ListRank(rank) else { preconditionFailure("\(rank) is a rank") }
    return ExpensePresetRecord(
      id: id(number), name: "Preset \(number)", unitMinor: unitMinor, currency: MoneyReadsFixture.currency(currency), category: MoneyReadsFixture.category(category),
      merchant: merchant, tap: .known(tap), rank: rank)
  }

  static func draft(_ name: String = "Milk", unitMinor: Int64 = 650, currency: String = "EUR", merchant: String? = nil, tap: ExpensePresetTap = .logNow)
    -> ExpensePresetDraft
  {
    ExpensePresetDraft(name: name, unitMinor: unitMinor, currency: MoneyReadsFixture.currency(currency), category: food, merchant: merchant, tap: .known(tap))
  }

  static func remove(_ number: Int, in store: VaultStore) async throws {
    try await MoneyReadsFixture.write(store) { transaction in _ = try ExpensePresetRecord.remove(ExpensePresetRecord.ref(id(number)), in: &transaction) }
  }

  static func live(in store: VaultStore) async throws -> [ExpensePresetRecord] {
    try await store.read { transaction in try ExpensePresetRecord.listing(in: transaction) }.entries.filter { !$0.isRemoved }.map(\.record)
      .sorted(by: ExpensePresetRecord.precedes)
  }

  static func refusal(in store: VaultStore, _ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async -> FinanceError? {
    do {
      try await store.write { transaction in try body(&transaction) }
      return nil
    } catch {
      switch error {
      case .aborted(let inner as FinanceError): return inner
      case .aborted(CommandIssueError.refused(.finance(let inner))): return inner
      default: return .store("unexpected \(error)")
      }
    }
  }
}
