import Foundation
import ShadowStore

/// Why a tap on a preset opens the filled-in expense form instead of logging.
public enum ExpensePresetStaleness: Hashable, Sendable {
  /// No live budget keeps its currency.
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
  public let categoryLabel: String?

  public var id: UUID { preset.id }
}

/// The live presets in the owner's order, each with whether a tap can log it as it stands.
public enum ExpensePresetReads {
  public static func load(in store: VaultStore) async throws(AccrueReadError) -> [ExpensePresetEntry] {
    try await readCall { () async throws(StoreError) in try await store.read { transaction in try entries(from: transaction) } }
  }

  public static func observe(in store: VaultStore) -> AsyncThrowingStream<[ExpensePresetEntry], any Error> {
    ReadObservation.observe(store, { transaction in try entries(from: transaction) }, build: { $0 })
  }

  static func entries(from transaction: ReadTransaction) throws(AccrueReadError) -> [ExpensePresetEntry] {
    let offered: Set<CurrencyCode>
    do throws(FinanceError) {
      offered = Set(try Budgets.live(in: transaction).live.map(\.currency))
    } catch {
      throw .finance(error)
    }
    do throws(StoreError) {
      let presets = try ExpensePresetRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record).sorted(by: ExpensePresetRecord.precedes)
      let categories = try ExpenseCategoryRecord.listing(in: transaction).entries.map(\.record)
      let available = Set(MoneyBook.builtInCategories).union(categories.map(\.categoryKey)).subtracting(categories.filter(\.archived).map(\.categoryKey))
      let labels = Dictionary(categories.map { ($0.categoryKey, $0.label) }) { first, _ in first }
      return presets.map { preset in
        ExpensePresetEntry(preset: preset, readiness: readiness(of: preset, offered: offered, available: available), categoryLabel: labels[preset.category])
      }
    } catch {
      throw AccrueReadError(error)
    }
  }

  private static func readiness(of preset: ExpensePresetRecord, offered: Set<CurrencyCode>, available: Set<CategoryKey>) -> ExpensePresetReadiness {
    if !offered.contains(preset.currency) { return .needsForm(.currencyNotOffered) }
    if !available.contains(preset.category) { return .needsForm(.categoryUnavailable) }
    return .ready
  }
}
