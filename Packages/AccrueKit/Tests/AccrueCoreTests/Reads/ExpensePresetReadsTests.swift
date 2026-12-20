import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Expense preset reads", TestTimeLimit.standard)
struct ExpensePresetReadsTests {
  private typealias P = ExpensePresetFixture

  private static func readiness(_ store: VaultStore) async throws -> [UUID: ExpensePresetReadiness] {
    Dictionary(uniqueKeysWithValues: try await ExpensePresetReads.load(in: store).map { ($0.id, $0.readiness) })
  }

  @Test func shouldListLivePresetsInRankOrderWithWhetherATapCanLogThem() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(
      store,
      [
        MoneyReadsFixture.main(), MoneyReadsFixture.monthly("USD"), ExpenseCategoryRecord(key: MoneyReadsFixture.category("pets"), label: "Pets"),
        ExpenseCategoryRecord(key: MoneyReadsFixture.category("travel"), label: "Travel", archived: true),
        ExpenseCategoryRecord(key: MoneyReadsFixture.category("home"), label: "Home", archived: true),
        P.preset(1, rank: "k"), P.preset(2, rank: "F", currency: "USD", category: "pets"), P.preset(3, rank: "V", currency: "GBP"),
        P.preset(4, rank: "r", category: "travel"), P.preset(5, rank: "w", category: "wigs"), P.preset(6, rank: "x", category: "home"),
        P.preset(7, rank: "y", currency: "GBP", category: "travel"), P.preset(8, rank: "N"),
      ])
    try await P.remove(8, in: store)
    let entries = try await ExpensePresetReads.load(in: store)
    #expect(entries.map(\.id) == [2, 3, 1, 4, 5, 6, 7].map(P.id))
    #expect(
      entries.map(\.readiness) == [
        .ready, .needsForm(.currencyNotOffered), .ready, .needsForm(.categoryUnavailable), .needsForm(.categoryUnavailable),
        .needsForm(.categoryUnavailable), .needsForm(.currencyNotOffered),
      ])
  }

  @Test func shouldOfferOnlyTheCurrenciesOfLiveBudgets() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.main(), P.preset(1, rank: "F"), P.preset(2, rank: "V", currency: "USD")])
    #expect(try await Self.readiness(store) == [P.id(1): .ready, P.id(2): .needsForm(.currencyNotOffered)])
  }

  @Test func shouldObserveAPresetBecomingReadyAndBeingDeleted() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.main(), P.preset(1, rank: "F", currency: "USD")])
    var entries = ExpensePresetReads.observe(in: store).makeAsyncIterator()
    #expect(try await entries.next()?.map(\.readiness) == [.needsForm(.currencyNotOffered)])
    try await MoneyReadsFixture.write(store) { transaction in
      try MoneyReadsFixture.monthly("USD").create(in: &transaction)
    }
    #expect(try await entries.next()?.map(\.readiness) == [.ready])
    try await MoneyReadsFixture.write(store) { transaction in try ExpensePresetEdits.delete(P.id(1), in: &transaction) }
    #expect(try await entries.next()?.isEmpty == true)
  }
}
