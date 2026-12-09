import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Expense preset reads", TestTimeLimit.standard)
struct ExpensePresetReadsTests {
  private typealias P = ExpensePresetFixture

  private static func settings(enabled: [String]) -> AccountSettingsRecord {
    AccountSettingsRecord(defaultCurrency: MoneyReadsFixture.currency("EUR"), enabledCurrencies: enabled.map(MoneyReadsFixture.currency))
  }

  private static func readiness(_ stores: MemoirStores) async throws -> [UUID: ExpensePresetReadiness] {
    Dictionary(uniqueKeysWithValues: try await ExpensePresetReads.load(in: stores).map { ($0.id, $0.readiness) })
  }

  @Test func shouldListLivePresetsInRankOrderWithWhetherATapCanLogThem() async throws {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(
      stores.main,
      [
        Self.settings(enabled: ["EUR", "USD"]), ExpenseCategoryRecord(key: MoneyReadsFixture.category("pets"), label: "Pets"),
        ExpenseCategoryRecord(key: MoneyReadsFixture.category("travel"), label: "Travel", archived: true),
        ExpenseCategoryRecord(key: MoneyReadsFixture.category("home"), label: "Home", archived: true),
        P.preset(1, rank: "k"), P.preset(2, rank: "F", currency: "USD", category: "pets"), P.preset(3, rank: "V", currency: "GBP"),
        P.preset(4, rank: "r", category: "travel"), P.preset(5, rank: "w", category: "wigs"), P.preset(6, rank: "x", category: "home"),
        P.preset(7, rank: "y", currency: "GBP", category: "travel"), P.preset(8, rank: "N"),
      ])
    try await P.remove(8, in: stores.main)
    let entries = try await ExpensePresetReads.load(in: stores)
    #expect(entries.map(\.id) == [2, 3, 1, 4, 5, 6, 7].map(P.id))
    #expect(
      entries.map(\.readiness) == [
        .ready, .needsForm(.currencyNotOffered), .ready, .needsForm(.categoryUnavailable), .needsForm(.categoryUnavailable),
        .needsForm(.categoryUnavailable), .needsForm(.currencyNotOffered),
      ])
  }

  @Test func shouldOfferOnlyTheHomeCurrencyWhenNoneIsEnabled() async throws {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(stores.main, [Self.settings(enabled: []), P.preset(1, rank: "F"), P.preset(2, rank: "V", currency: "USD")])
    #expect(try await Self.readiness(stores) == [P.id(1): .ready, P.id(2): .needsForm(.currencyNotOffered)])
  }

  @Test func shouldOfferNoCurrencyBeforeTheVaultHasSettings() async throws {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(stores.main, [P.preset(1, rank: "F")])
    #expect(try await Self.readiness(stores) == [P.id(1): .needsForm(.currencyNotOffered)])
  }

  @Test func shouldObserveAPresetBecomingReadyAndBeingDeleted() async throws {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(stores.main, [Self.settings(enabled: []), P.preset(1, rank: "F", currency: "USD")])
    var entries = ExpensePresetReads.observe(in: stores).makeAsyncIterator()
    #expect(try await entries.next()?.map(\.readiness) == [.needsForm(.currencyNotOffered)])
    try await MoneyReadsFixture.write(stores.main) { transaction in
      try AccountSettingsRecord.edit(MemoirKey.accountSettings.ref, in: &transaction) { $0.enabledCurrencies = [MoneyReadsFixture.currency("USD")] }
    }
    #expect(try await entries.next()?.map(\.readiness) == [.ready])
    try await MoneyReadsFixture.write(stores.main) { transaction in try ExpensePresetEdits.delete(P.id(1), in: &transaction) }
    #expect(try await entries.next()?.isEmpty == true)
  }
}
