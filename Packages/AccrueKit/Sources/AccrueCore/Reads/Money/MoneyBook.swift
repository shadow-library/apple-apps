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
  /// Every subscription's name, deleted ones included, since their charges stay.
  public let subscriptionNames: [UUID: String]
  public let confirmations: [CycleConfirmation]
  public let categoryRecords: [ExpenseCategoryRecord]
  /// The names in the category records; a built-in category without one has none.
  public let categoryLabels: [CategoryKey: String]
  /// Per refunded expense: the total of all its refunds, kept after a later edit of the amount.
  public let refundedMinor: [UUID: Int64]
  /// Per expense whose latest amount-moving edit is a refund: what the refunds since the amount was last set by anything else returned, so that the
  /// amount before them is the amount plus this.
  public let latestRefundRunMinor: [UUID: Int64]
  public let unreadable: Int
  /// The built-in categories in their order, then any other category a record names, by key.
  public let categoryKeys: [CategoryKey]

  public init(
    settings: AccountSettingsRecord?, expenses: [ExpenseRecord], subscriptions: [SubscriptionRecord] = [], subscriptionNames: [UUID: String]? = nil,
    confirmations: [CycleConfirmation] = [], categoryRecords: [ExpenseCategoryRecord] = [], refundedMinor: [UUID: Int64] = [:],
    latestRefundRunMinor: [UUID: Int64] = [:], unreadable: Int = 0
  ) {
    self.settings = settings
    self.expenses = expenses
    self.subscriptions = subscriptions
    self.subscriptionNames = subscriptionNames ?? Dictionary(subscriptions.map { ($0.id, $0.name) }) { first, _ in first }
    self.confirmations = confirmations
    self.categoryRecords = categoryRecords
    categoryLabels = Dictionary(categoryRecords.map { ($0.categoryKey, $0.label) }) { first, _ in first }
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
      let subscriptions = try SubscriptionRecord.listing(in: transaction)
      let categories = try ExpenseCategoryRecord.listing(in: transaction)
      let changes = try ExpenseChangeRecord.listing(in: transaction)
      let refunds = ExpenseRefundState.refunded(changes.entries)
      return MoneyBook(
        settings: ledger.settings, expenses: ledger.expenses, subscriptions: subscriptions.entries.filter { !$0.isRemoved }.map(\.record),
        subscriptionNames: Dictionary(subscriptions.entries.map { ($0.record.id, $0.record.name) }) { first, _ in first }, confirmations: ledger.confirmations,
        categoryRecords: categories.entries.map(\.record),
        refundedMinor: refunds.totals, latestRefundRunMinor: refunds.latestRun,
        unreadable: ledger.unreadable + subscriptions.unreadable + categories.unreadable + changes.unreadable)
    } catch {
      throw AccrueReadError(error)
    }
  }

  public func chargeName(of expense: ExpenseRecord) -> String? {
    expense.cycle.flatMap { subscriptionNames[$0.subscription] }
  }

  func category(of expense: ExpenseRecord) -> CategoryKey {
    guard let uncategorised = Self.uncategorised, !categoryKeys.contains(expense.category) else { return expense.category }
    return uncategorised
  }
}

/// One category's share of what a stretch spent in one currency.
public struct CategorySlice: Sendable, Hashable {
  public let category: CategoryKey
  public let label: String?
  public let count: Int
  public let totalMinor: Int64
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
  /// The expenses in `currency` by category, every category listed, largest first, the category order breaking ties.
  func breakdown(_ expenses: [ExpenseRecord], in currency: CurrencyCode) throws(FinanceError) -> [CategorySlice] {
    let grouped = Dictionary(grouping: expenses.filter { $0.currency == currency }, by: category(of:))
    var totals = [(offset: Int, key: CategoryKey, count: Int, minor: Int64)]()
    for (offset, key) in categoryKeys.enumerated() {
      let members = grouped[key] ?? []
      totals.append((offset, key, members.count, try MoneyAmount.sum(of: members, in: currency)))
    }
    totals.sort { $0.minor != $1.minor ? $0.minor > $1.minor : $0.offset < $1.offset }
    return totals.map { CategorySlice(category: $0.key, label: categoryLabels[$0.key], count: $0.count, totalMinor: $0.minor) }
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
