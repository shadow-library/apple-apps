import Foundation
import ShadowText

/// The days an expense list covers.
public enum ExpenseDates: Sendable, Hashable {
  case any
  /// A period, a month, or days the owner picked.
  case span(DateSpan)
  /// A trip's dates as the trip has them now; nothing once it is deleted.
  case trip(UUID)
}

/// What kind of expense it is. An expense is one-time or a subscription's charge; the other kinds are facts an expense of either may also have.
public enum ExpenseKind: String, Sendable, Hashable, CaseIterable {
  case oneTime = "one_time"
  case subscriptionCharge = "subscription_charge"
  /// Refunded in whole or in part (`ExpenseRefundState`).
  case refunded
  case fromSavings = "from_savings"
  case withReceipt = "with_receipt"
}

/// An amount an expense must reach or stay within, in one currency: only expenses in that currency are compared.
public struct ExpenseAmountBound: Sendable, Hashable {
  public enum Comparison: String, Sendable, Hashable, CaseIterable {
    case atLeast = "at_least"
    case atMost = "at_most"
  }

  public var currency: CurrencyCode
  public var comparison: Comparison
  public var minor: Int64

  public init(currency: CurrencyCode, comparison: Comparison, minor: Int64) {
    self.currency = currency
    self.comparison = comparison
    self.minor = minor
  }

  func admits(_ expense: ExpenseRecord) -> Bool {
    guard expense.currency == currency else { return false }
    switch comparison {
    case .atLeast: return expense.amountMinor >= minor
    case .atMost: return expense.amountMinor <= minor
    }
  }
}

/// Which expenses a list shows. An empty set admits everything along its dimension; a set with several members admits an expense matching any of
/// them; an expense is listed only when every dimension admits it.
public struct ExpenseFilter: Sendable, Hashable {
  public var dates: ExpenseDates
  public var currencies: Set<CurrencyCode>
  /// The budget each expense counts in (`BudgetAssignment`).
  public var budgets: Set<UUID>
  /// Matched as the lists show categories: one the vault no longer knows counts as uncategorized.
  public var categories: Set<CategoryKey>
  public var amount: ExpenseAmountBound?
  public var kinds: Set<ExpenseKind>

  public init(
    dates: ExpenseDates = .any, currencies: Set<CurrencyCode> = [], budgets: Set<UUID> = [], categories: Set<CategoryKey> = [], amount: ExpenseAmountBound? = nil,
    kinds: Set<ExpenseKind> = []
  ) {
    self.dates = dates
    self.currencies = currencies
    self.budgets = budgets
    self.categories = categories
    self.amount = amount
    self.kinds = kinds
  }

  /// Nothing but the dates narrows the list.
  public var narrowsOnlyByDate: Bool {
    currencies.isEmpty && budgets.isEmpty && categories.isEmpty && amount == nil && kinds.isEmpty
  }

  /// The expenses every dimension admits whose note, merchant or subscription's name holds `search`, trimmed, whatever its case and accents, in the order given.
  func matching(_ expenses: [ExpenseRecord], book: MoneyBook, budgets: BudgetBook, search: String) -> [ExpenseRecord] {
    let needle = Self.folded(search.jsTrim())
    let span = span(in: budgets)
    if case .trip = dates, span == nil { return [] }
    return expenses.filter { expense in
      (span?.contains(expense.occurredOn) ?? true) && (currencies.isEmpty || currencies.contains(expense.currency))
        && (self.budgets.isEmpty || budgets.assignments.assignments[expense.id].map { self.budgets.contains($0.budget) } == true)
        && (categories.isEmpty || categories.contains(book.category(of: expense))) && (amount?.admits(expense) ?? true)
        && (kinds.isEmpty || kinds.contains { Self.matches(expense, kind: $0, book: book) })
        && (needle.isEmpty || Self.folded([expense.note, expense.merchant, book.chargeName(of: expense)].compactMap(\.self).joined(separator: " ")).contains(needle))
    }
  }

  private static func folded(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }

  /// The days `dates` names; nil for any day, or for a trip that is no longer live.
  func span(in budgets: BudgetBook) -> DateSpan? {
    switch dates {
    case .any: return nil
    case .span(let span): return span
    case .trip(let id):
      guard case .trip(let from, let through)? = budgets.assignments.budgets.budget(id)?.record.period else { return nil }
      return DateSpan(start: from, end: through)
    }
  }

  private static func matches(_ expense: ExpenseRecord, kind: ExpenseKind, book: MoneyBook) -> Bool {
    switch kind {
    case .oneTime: expense.cycle == nil
    case .subscriptionCharge: expense.cycle != nil
    case .refunded: ExpenseRefundState(expense, refundedMinor: book.refundedMinor[expense.id]) != nil
    case .fromSavings: expense.savingsPortionMinor > 0
    case .withReceipt: expense.receipt != nil
    }
  }
}

/// What the expense filters can pick from: the currencies and categories the live expenses use, the live budgets, and the months from the earliest
/// expense's to today's.
public struct ExpenseFilterOptions: Sendable, Equatable {
  /// In the budgets' order, then by code.
  public let currencies: [CurrencyCode]
  /// In the categories' own order.
  public let categories: [CategoryEntry]
  /// By the day each was created.
  public let budgets: [LiveBudget]
  /// Newest first, the month holding today always among them.
  public let months: [DateSpan]

  public var trips: [LiveBudget] { budgets.filter { $0.record.period != .monthly }.sorted { Self.start(of: $0) > Self.start(of: $1) } }

  public static func make(_ book: MoneyBook, budgets: BudgetBook, today: LocalDate) throws(FinanceError) -> ExpenseFilterOptions {
    let categories = Set(book.expenses.map(book.category(of:)))
    guard let current = DateSpan.month(of: today) else { throw .dateOutOfRange }
    var months = [current]
    let earliest = book.expenses.map(\.occurredOn).min() ?? today
    while let last = months.last, last.start > earliest, let previous = last.start.adding(days: -1).flatMap(DateSpan.month(of:)) {
      months.append(previous)
    }
    return ExpenseFilterOptions(
      currencies: budgets.budgets.ordered(book.expenses.map(\.currency)), categories: book.categoryEntries.filter { categories.contains($0.key) },
      budgets: budgets.budgets.live, months: months)
  }

  private static func start(of budget: LiveBudget) -> LocalDate {
    guard case .trip(let from, _) = budget.record.period else { return budget.record.createdOn }
    return from
  }
}
