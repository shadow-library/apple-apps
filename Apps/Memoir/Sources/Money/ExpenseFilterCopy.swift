import Foundation
import MemoirCore

/// The words of the expense filters and sort, localized in `Money.xcstrings`; a filter value reads the same on its chip and in the Filters sheet.
enum ExpenseFilterCopy {
  static func sort(_ sort: ExpenseSort) -> String {
    switch sort {
    case .newest: String(localized: "Newest first", table: "Money")
    case .oldest: String(localized: "Oldest first", table: "Money")
    case .largest: String(localized: "Largest first", table: "Money")
    }
  }

  static func kind(_ kind: ExpenseKind) -> String {
    switch kind {
    case .oneTime: String(localized: "One-time", table: "Money")
    case .subscriptionCharge: String(localized: "Subscription charges", table: "Money")
    case .refunded: String(localized: "Refunded", table: "Money")
    case .fromSavings: String(localized: "Paid from savings", table: "Money")
    case .withReceipt: String(localized: "With a receipt", table: "Money")
    }
  }

  static func comparison(_ comparison: ExpenseAmountBound.Comparison) -> String {
    switch comparison {
    case .atLeast: String(localized: "At least", table: "Money")
    case .atMost: String(localized: "At most", table: "Money")
    }
  }

  static func amount(_ bound: ExpenseAmountBound, locale: Locale) -> String {
    let money = MoneyText.formatted(bound.minor, bound.currency, locale: locale)
    return switch bound.comparison {
    case .atLeast: String(localized: "At least \(money)", table: "Money")
    case .atMost: String(localized: "At most \(money)", table: "Money")
    }
  }

  /// "This month" for the month holding today, a month by its name, a trip by its name, else the days.
  static func dates(_ dates: ExpenseDates, budgets: [LiveBudget], today: LocalDate, locale: Locale) -> String? {
    switch dates {
    case .any:
      return nil
    case .trip(let id):
      return BudgetCopy.name(id: id, stored: budgets.first { $0.id == id }?.record.name)
    case .span(let span) where span == DateSpan.month(of: today):
      return String(localized: "This month", table: "Money")
    case .span(let span) where span == DateSpan.month(of: span.start):
      return MoneyDates.month(span.start, locale: locale)
    case .span(let span):
      return BudgetCopy.dates(span.start, span.end, locale: locale)
    }
  }
}

/// One filter on the full expense list, shown as a chip that removes it.
struct ExpenseFilterChip: Equatable, Identifiable, Sendable {
  enum Key: Hashable, Sendable {
    case dates
    case currency(CurrencyCode)
    case budget(UUID)
    case category(CategoryKey)
    case amount
    case kind(ExpenseKind)

    /// Stable across launches, for the chip's identifier.
    var stableKey: String {
      switch self {
      case .dates: "dates"
      case .currency(let code): "currency-\(code.code)"
      case .budget(let id): "budget-\(id.uuidString)"
      case .category(let key): "category-\(key.key)"
      case .amount: "amount"
      case .kind(let kind): "kind-\(kind.rawValue)"
      }
    }
  }

  let key: Key
  let title: String

  var id: Key { key }
  var identifier: String { MoneyAccessibilityID.expensesChip(key.stableKey) }

  /// In the order the Filters sheet lists them: dates, currencies, budgets, categories, amount, kinds.
  static func chips(_ filter: ExpenseFilter, options: ExpenseFilterOptions, today: LocalDate, locale: Locale) -> [ExpenseFilterChip] {
    var chips = [ExpenseFilterChip]()
    if let dates = ExpenseFilterCopy.dates(filter.dates, budgets: options.budgets, today: today, locale: locale) {
      chips.append(ExpenseFilterChip(key: .dates, title: dates))
    }
    chips += filter.currencies.sorted { $0.code < $1.code }.map { ExpenseFilterChip(key: .currency($0), title: $0.code) }
    chips += options.budgets.filter { filter.budgets.contains($0.id) }.map { ExpenseFilterChip(key: .budget($0.id), title: BudgetCopy.name(of: $0)) }
    let gone = filter.budgets.subtracting(options.budgets.map(\.id)).sorted { $0.uuidString < $1.uuidString }
    chips += gone.map { ExpenseFilterChip(key: .budget($0), title: BudgetCopy.name(id: $0, stored: nil)) }
    let labels = Dictionary(options.categories.map { ($0.key, $0.label) }) { first, _ in first }
    chips += filter.categories.sorted { $0.key < $1.key }.map { key in
      ExpenseFilterChip(key: .category(key), title: MoneyLabels.categoryName(key, label: labels[key] ?? nil))
    }
    if let amount = filter.amount { chips.append(ExpenseFilterChip(key: .amount, title: ExpenseFilterCopy.amount(amount, locale: locale))) }
    chips += ExpenseKind.allCases.filter(filter.kinds.contains).map { ExpenseFilterChip(key: .kind($0), title: ExpenseFilterCopy.kind($0)) }
    return chips
  }
}
