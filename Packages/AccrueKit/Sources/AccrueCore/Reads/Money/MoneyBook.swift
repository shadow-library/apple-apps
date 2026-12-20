import Foundation
import ShadowCore
import ShadowStore

/// The money records, read in one transaction: what every Money read model is computed from.
public struct MoneyBook: Sendable, Equatable {
  public static let builtInCategories: [CategoryKey] = ["food", "groceries", "transport", "bills", "health", "shopping", "home", "subs", "uncat"].compactMap(
    CategoryKey.init)
  public static let uncategorised = CategoryKey("uncat")

  public let settings: AccountSettingsRecord?
  public let expenses: [ExpenseRecord]
  public let subscriptions: [SubscriptionRecord]
  public let confirmations: [CycleConfirmation]
  public let categoryRecords: [ExpenseCategoryRecord]
  /// Per refunded expense: the total of all its refunds, kept after a later edit of the amount.
  public let refundedMinor: [UUID: Int64]
  /// Per expense whose latest amount-moving edit is a refund: what the refunds since the amount was last set by anything else returned, so that the
  /// amount before them is the amount plus this.
  public let latestRefundRunMinor: [UUID: Int64]
  public let unreadable: Int
  /// The built-in categories in their order, then any other category a record names, by key.
  public let categoryKeys: [CategoryKey]

  public init(
    settings: AccountSettingsRecord?, expenses: [ExpenseRecord], subscriptions: [SubscriptionRecord] = [],
    confirmations: [CycleConfirmation] = [], categoryRecords: [ExpenseCategoryRecord] = [], refundedMinor: [UUID: Int64] = [:],
    latestRefundRunMinor: [UUID: Int64] = [:], unreadable: Int = 0
  ) {
    self.settings = settings
    self.expenses = expenses
    self.subscriptions = subscriptions
    self.confirmations = confirmations
    self.categoryRecords = categoryRecords
    self.refundedMinor = refundedMinor
    self.latestRefundRunMinor = latestRefundRunMinor
    self.unreadable = unreadable
    categoryKeys = Self.builtInCategories + Set(categoryRecords.map(\.categoryKey)).subtracting(Self.builtInCategories).sorted { $0.key < $1.key }
  }

  private static let memoKey = ReadMemoKey("com.shadow.library.accruecore.money-book")

  public static func load(from transaction: ReadTransaction) throws(AccrueReadError) -> MoneyBook {
    try transaction.memoized(memoKey) { () throws(AccrueReadError) in try reading(transaction) }
  }

  private static func reading(_ transaction: ReadTransaction) throws(AccrueReadError) -> MoneyBook {
    let ledger: FinanceLedger
    do throws(FinanceError) {
      ledger = try FinanceLedger.load(from: transaction)
    } catch {
      throw .finance(error)
    }
    do throws(StoreError) {
      let subscriptions = try ReadSources.listing(SubscriptionRecord.self, in: transaction)
      let categories = try ExpenseCategoryRecord.listing(in: transaction)
      let changes = try ExpenseChangeRecord.listing(in: transaction)
      let refunds = ExpenseRefundState.refunded(changes.entries)
      return MoneyBook(
        settings: ledger.settings, expenses: ledger.expenses, subscriptions: subscriptions.records, confirmations: ledger.confirmations,
        categoryRecords: categories.entries.map(\.record),
        refundedMinor: refunds.totals, latestRefundRunMinor: refunds.latestRun,
        unreadable: ledger.unreadable + subscriptions.unreadable + categories.unreadable + changes.unreadable)
    } catch {
      throw AccrueReadError(error)
    }
  }

  func category(of expense: ExpenseRecord) -> CategoryKey {
    guard let uncategorised = Self.uncategorised, !categoryKeys.contains(expense.category) else { return expense.category }
    return uncategorised
  }
}

/// One category's share of what a stretch spent in one currency.
public struct CategorySlice: Sendable, Hashable {
  public let category: CategoryKey
  public let count: Int
  public let totalMinor: Int64
  public let percentOfLargest: Int
}

/// Spending in one currency.
public struct CurrencyTotal: Sendable, Hashable {
  public let currency: CurrencyCode
  public let count: Int
  public let totalMinor: Int64
}

/// One currency's spending by category.
public struct CurrencyBreakdown: Sendable, Hashable {
  public let currency: CurrencyCode
  /// Largest first.
  public let categories: [CategorySlice]
}

extension MoneyBook {
  /// The expenses in `currency` by category, every category listed, largest first, the category order breaking ties, each against the largest.
  func breakdown(_ expenses: [ExpenseRecord], in currency: CurrencyCode) throws(FinanceError) -> [CategorySlice] {
    let grouped = Dictionary(grouping: expenses.filter { $0.currency == currency }, by: category(of:))
    var totals = [(offset: Int, key: CategoryKey, count: Int, minor: Int64)]()
    for (offset, key) in categoryKeys.enumerated() {
      let members = grouped[key] ?? []
      totals.append((offset, key, members.count, try MoneyAmount.sum(of: members, in: currency)))
    }
    totals.sort { $0.minor != $1.minor ? $0.minor > $1.minor : $0.offset < $1.offset }
    let largest = totals.first?.minor ?? 0
    return totals.map { entry in
      let percent = largest > 0 ? Int(clamping: Exact.roundHalfUp(Int128(entry.minor) * 100, Int128(largest))) : 0
      return CategorySlice(category: entry.key, count: entry.count, totalMinor: entry.minor, percentOfLargest: percent)
    }
  }
}

extension Budgets {
  /// What `expenses` come to in each currency, in the budgets' order.
  func totals(_ expenses: [ExpenseRecord]) throws(FinanceError) -> [CurrencyTotal] {
    let grouped = Dictionary(grouping: expenses, by: \.currency)
    return try ordered(grouped.keys).map { currency throws(FinanceError) in
      let members = grouped[currency] ?? []
      return CurrencyTotal(currency: currency, count: members.count, totalMinor: try MoneyAmount.sum(of: members, in: currency))
    }
  }
}

extension MoneyAmount {
  static func sum(of expenses: [ExpenseRecord], in currency: CurrencyCode) throws(FinanceError) -> Int64 {
    try sum(expenses.map { MoneyAmount(amountMinor: $0.amountMinor, currency: $0.currency) }, in: currency).amountMinor
  }
}
