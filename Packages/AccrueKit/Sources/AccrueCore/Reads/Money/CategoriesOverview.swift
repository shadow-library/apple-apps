/// A category as the Categories screen lists it. A built-in category without its record is shown unarchived under the app's own name for it.
public struct CategoryEntry: Sendable, Hashable {
  public let key: CategoryKey
  public let isBuiltIn: Bool
  /// `CategoryEdits` never archives these: the uncategorised and subscriptions categories.
  public let isPermanent: Bool
  /// The label its record holds, if any.
  public let label: String?
  public let isArchived: Bool
  public let essential: CategoryEssential
}

public struct CategoriesOverview: Sendable, Hashable {
  public let categories: [CategoryEntry]
  /// This month's spending by category in each currency it spent in, in the budgets' order, every category listed.
  public let thisMonth: [CurrencyBreakdown]

  public static func make(_ book: MoneyBook, budgets: Budgets, today: LocalDate) throws(FinanceError) -> CategoriesOverview {
    guard let month = DateSpan.month(of: today) else { throw .dateOutOfRange }
    let expenses = book.expenses.filter { month.contains($0.occurredOn) }
    return CategoriesOverview(
      categories: book.categoryEntries,
      thisMonth: try budgets.ordered(expenses.map(\.currency)).map { currency throws(FinanceError) in
        CurrencyBreakdown(currency: currency, categories: try book.breakdown(expenses, in: currency))
      })
  }
}

extension MoneyBook {
  /// Every category in its order, with its record's label and state.
  var categoryEntries: [CategoryEntry] {
    let records = Dictionary(categoryRecords.map { ($0.categoryKey, $0) }) { first, _ in first }
    let essentials = essentials
    return categoryKeys.map { key in
      CategoryEntry(
        key: key, isBuiltIn: MoneyBook.builtInCategories.contains(key), isPermanent: CategoryEdits.permanent.contains(key.key),
        label: records[key]?.label, isArchived: records[key]?.archived ?? false,
        essential: essentials.essential(key))
    }
  }
}
