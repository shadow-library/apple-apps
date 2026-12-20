import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Budgeted currencies", TestTimeLimit.quick)
struct BudgetedCurrencyTests {
  private static let usd = MoneyReadsFixture.currency("USD")
  private static let eur = MoneyReadsFixture.currency("EUR")
  private static let trip = BudgetStandingsFixture.trip(1, usd, limitMinor: 50_000, from: "2026-11-10", through: "2026-11-20")
  private static let moment = MoneyReadsFixture.moment(on: MoneyReadsFixture.date("2026-11-21"))

  private static func store(_ records: [any AccrueRecord] = []) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.main()] + records)
    return store
  }

  private static func create(_ expense: ExpenseRecord, in store: VaultStore) async throws {
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.create(expense, today: moment.today, in: &transaction) }
  }

  @Test func shouldRefuseAnExpenseInACurrencyNoBudgetCovers() async throws {
    let store = try await Self.store()
    let refused = await ExpensePresetFixture.refusal(in: store) { transaction in
      try ExpenseEdits.create(MoneyReadsFixture.expense(1, 100, "USD", on: "2026-11-20"), today: Self.moment.today, in: &transaction)
    }
    #expect(refused == .currencyNotBudgeted(Self.usd))
    #expect(try await store.read { transaction in try ExpenseRecord.listing(in: transaction) }.entries.isEmpty)
    try await Self.create(MoneyReadsFixture.expense(1, 100, "EUR", on: "2026-11-20"), in: store)
  }

  @Test(arguments: [["EUR", "DKK", "USD", "CHF"], ["CHF", "USD", "DKK", "EUR"], ["USD", "EUR", "CHF", "DKK"]])
  func shouldOrderBudgetsOfOneDayAsTheyWereCreated(_ codes: [String]) async throws {
    let store = try AccrueStore.openInMemory()
    for code in codes {
      let currency = MoneyReadsFixture.currency(code)
      try await MoneyReadsFixture.write(store) { transaction in
        try BudgetEdits.create(BudgetDraft(currency: currency, period: .monthly), id: BudgetRecord.monthlyID(for: currency), today: Self.moment.today, in: &transaction)
      }
    }
    #expect(try await store.read { transaction in try Budgets.live(in: transaction) }.currencies.map(\.code) == codes)
    #expect(try await MoneyReads.overview(in: store, today: Self.moment.today).usualCurrency?.code == codes[0])
  }

  @Test func shouldTakeAnExpenseInATripsCurrencyOnlyWithinItsDates() async throws {
    let store = try await Self.store([Self.trip])
    try await Self.create(MoneyReadsFixture.expense(1, 100, "USD", on: "2026-11-20"), in: store)
    for (number, day) in [(2, "2026-11-09"), (3, "2026-11-21")] {
      let refused = await ExpensePresetFixture.refusal(in: store) { transaction in
        try ExpenseEdits.create(MoneyReadsFixture.expense(number, 100, "USD", on: day), today: Self.moment.today, in: &transaction)
      }
      #expect(refused == .currencyNotBudgeted(Self.usd), "\(day)")
    }
    let moved = await ExpensePresetFixture.refusal(in: store) { transaction in
      _ = try ExpenseEdits.update(MoneyReadsFixture.id(1), at: Self.moment, in: &transaction) { $0.occurredOn = MoneyReadsFixture.date("2026-11-21") }
    }
    #expect(moved == .currencyNotBudgeted(Self.usd), "an edit may not take an expense out of its last budget")
  }

  @Test func shouldKeepAnExpenseEditableAndRecreatableAfterItsBudgetIsDeleted() async throws {
    let store = try await Self.store()
    let expense = MoneyReadsFixture.expense(1, 100, "EUR", on: "2026-11-20")
    try await Self.create(expense, in: store)
    try await MoneyReadsFixture.write(store) { transaction in
      _ = try BudgetEdits.delete(MoneyReadsFixture.mainID, today: Self.moment.today, in: &transaction)
      _ = try ExpenseEdits.update(expense.id, at: Self.moment, in: &transaction) { $0.note = "Lunch" }
      _ = try ExpenseEdits.delete(expense.id, in: &transaction)
    }
    try await Self.create(expense, in: store)
    let entry = try await store.read { transaction in try ExpenseRecord.read(id: expense.id, in: transaction) }.entry
    #expect(entry?.isRemoved == false, "undoing a deletion works whatever budgets are left")
  }
}
