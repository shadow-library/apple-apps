import Foundation
import ShadowStore

/// Why a tap on a preset opens the filled-in expense form instead of logging.
public enum ExpensePresetStaleness: Hashable, Sendable {
  /// Its currency is neither the home currency nor an enabled one, or the vault has no home currency yet.
  case currencyNotOffered
  /// Its category is archived, or one this vault does not know.
  case categoryUnavailable
}

public enum ExpensePresetReadiness: Hashable, Sendable {
  case ready
  /// The currency is reported before the category when both are stale.
  case needsForm(ExpensePresetStaleness)
}

public struct ExpensePresetEntry: Hashable, Sendable, Identifiable {
  public let preset: ExpensePresetRecord
  public let readiness: ExpensePresetReadiness

  public var id: UUID { preset.id }
}

/// The live presets in the owner's order, each with whether a tap can log it as it stands.
public enum ExpensePresetReads {
  public static func load(in stores: MemoirStores) async throws(MemoirReadError) -> [ExpensePresetEntry] {
    try await readCall { () async throws(StoreError) in try await stores.main.read { transaction in try entries(from: transaction) } }
  }

  public static func observe(in stores: MemoirStores) -> AsyncThrowingStream<[ExpensePresetEntry], any Error> {
    ReadObservation.observe(ObservedRead(stores.main) { transaction in try entries(from: transaction) }) { $0 }
  }

  static func entries(from transaction: ReadTransaction) throws(MemoirReadError) -> [ExpensePresetEntry] {
    let settings: AccountSettingsRecord?
    do throws(FinanceError) {
      settings = try FinanceLedger.settings(in: transaction)
    } catch {
      throw .finance(error)
    }
    do throws(StoreError) {
      let presets = try ExpensePresetRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record).sorted(by: ExpensePresetRecord.precedes)
      let categories = try ExpenseCategoryRecord.listing(in: transaction).entries.map(\.record)
      let offered = settings.map { Set([$0.defaultCurrency] + $0.enabledCurrencies) } ?? []
      let available = Set(MoneyBook.builtInCategories).union(categories.map(\.categoryKey)).subtracting(categories.filter(\.archived).map(\.categoryKey))
      return presets.map { preset in ExpensePresetEntry(preset: preset, readiness: readiness(of: preset, offered: offered, available: available)) }
    } catch {
      throw MemoirReadError(error)
    }
  }

  private static func readiness(of preset: ExpensePresetRecord, offered: Set<CurrencyCode>, available: Set<CategoryKey>) -> ExpensePresetReadiness {
    if !offered.contains(preset.currency) { return .needsForm(.currencyNotOffered) }
    if !available.contains(preset.category) { return .needsForm(.categoryUnavailable) }
    return .ready
  }
}
