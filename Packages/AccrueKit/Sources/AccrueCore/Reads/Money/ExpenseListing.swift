import Foundation
import ShadowCore
import ShadowText

/// The order an expense list takes. `largest` never compares amounts across currencies: it groups the expenses by currency, the currencies in the order
/// the summary gives them, and lists each currency's largest first, so the order rests on no exchange rate.
public enum ExpenseSort: String, Sendable, Hashable, CaseIterable {
  case newest
  case oldest
  case largest
}

public struct ExpenseQuery: Sendable, Hashable {
  public var filter: ExpenseFilter
  public var search: String
  public var sort: ExpenseSort
  public var page: PageRequest

  public init(filter: ExpenseFilter = ExpenseFilter(), search: String = "", sort: ExpenseSort = .newest, page: PageRequest = .all) {
    self.filter = filter
    self.search = search
    self.sort = sort
    self.page = page
  }
}

/// What the refunds of an expense came to: nothing, or the total refunded while the rest still stands. An edit of the amount afterwards does not cancel it.
public enum ExpenseRefundState: Sendable, Hashable {
  case full
  case partial(refundedMinor: Int64)

  public init?(_ expense: ExpenseRecord, refundedMinor: Int64?) {
    guard let refundedMinor, refundedMinor > 0 else { return nil }
    self = expense.amountMinor == 0 ? .full : .partial(refundedMinor: refundedMinor)
  }

  /// The total of every refund recorded for an expense, whatever the owner edited since, and for the expenses whose latest amount-moving edit is a
  /// refund the total of the refunds in that last run, which the amount's before-refund value is built from.
  static func refunded(_ changes: [AppendedEntry<ExpenseChangeRecord>]) -> (totals: [UUID: Int64], latestRun: [UUID: Int64]) {
    var moves = [UUID: [(clock: HLCTimestamp, refund: Bool, by: Int64)]]()
    for entry in changes {
      let change = entry.record
      guard let by = change.changes.lazy.compactMap({ move -> Int64? in if case .amount(let from, let to) = move { from - to } else { nil } }).first else { continue }
      let refund = if case .known(.refund)? = change.reason { true } else { false }
      moves[change.expense, default: []].append((entry.clock, refund, by))
    }
    var totals = [UUID: Int64]()
    var runs = [UUID: Int64]()
    for (expense, list) in moves {
      let total = list.lazy.filter(\.refund).reduce(Int64(0)) { $0 + $1.by }
      if total > 0 { totals[expense] = total }
      var run: Int64 = 0
      for move in list.sorted(by: { $0.clock < $1.clock }).reversed() {
        guard move.refund else { break }
        run += move.by
      }
      if run > 0 { runs[expense] = run }
    }
    return (totals, runs)
  }
}

public struct ExpenseRow: Sendable, Equatable {
  public let expense: ExpenseRecord
  public let inHome: HomeAmount
  /// Nil when the expense is in its budget's currency.
  public let inBudget: ExpenseInBudget?
  public let refund: ExpenseRefundState?
}

/// A run of a listing's rows under one header: a day's for the date orders, a currency's for `largest`. Its totals are those of every matching expense
/// of the day or currency, the rows on later pages included.
public struct ExpenseSection: Sendable, Equatable, Identifiable {
  public enum Key: Sendable, Hashable {
    case day(LocalDate)
    case currency(CurrencyCode)
  }

  public let key: Key
  /// Each currency's total as spent, ordered as `ExpenseSummary.currencies`; empty before the vault has its settings.
  public let totals: [CurrencyTotal]
  public let rows: [ExpenseRow]

  public var id: Key { key }
}

/// The whole matching set, whatever page is shown: how many expenses, each currency's total as spent and, for the owner who asks, all of it in the home
/// currency with what could not convert counted apart.
public struct ExpenseSummary: Sendable, Equatable {
  public let count: Int
  /// Largest first in the home currency when every one converts, else by code; empty before the vault has its settings.
  public let currencies: [CurrencyTotal]
  /// Nil before the vault has its settings.
  public let inHome: HomeTotal?
}

public struct ExpenseListing: Sendable, Equatable {
  /// `nil` until the vault has its settings, and then every row is `.awaitingRate`.
  public let home: CurrencyCode?
  public let rows: ReadPage<ExpenseRow>
  /// The page's rows under their headers, in the listing's order.
  public let sections: [ExpenseSection]
  public let summary: ExpenseSummary
  public let unreadable: Int

  public static func make(_ book: MoneyBook, budgets: BudgetBook, query: ExpenseQuery) throws(FinanceError) -> ExpenseListing {
    let matched = query.filter.matching(book.expenses, book: book, budgets: budgets, search: query.search)
    let converter = book.converter
    let totals = { (expenses: [ExpenseRecord]) throws(FinanceError) -> [CurrencyTotal] in
      try converter.map { converter throws(FinanceError) in try book.currencyTotals(expenses, converter: converter) } ?? []
    }
    let currencies = try totals(matched)
    let ordered = order(matched, by: query.sort, currencies: currencies.map(\.currency))
    let rows = ordered.map {
      ExpenseRow(
        expense: $0, inHome: converter?.homeAmount(of: $0) ?? .awaitingRate, inBudget: budgets.inBudget($0),
        refund: ExpenseRefundState($0, refundedMinor: book.refundedMinor[$0.id]))
    }
    let page = ReadPage(rows, page: query.page)
    let groups = Dictionary(grouping: matched) { section(of: $0, sort: query.sort) }
    var sections = [ExpenseSection]()
    for row in page.items {
      let key = section(of: row.expense, sort: query.sort)
      if sections.last?.key == key {
        let last = sections.removeLast()
        sections.append(ExpenseSection(key: key, totals: last.totals, rows: last.rows + [row]))
      } else {
        sections.append(ExpenseSection(key: key, totals: try totals(groups[key] ?? []), rows: [row]))
      }
    }
    let inHome = try converter.map { converter throws(FinanceError) in try HomeTotal(home: converter.home, expenses: matched, converter: converter) }
    return ExpenseListing(
      home: book.home, rows: page, sections: sections, summary: ExpenseSummary(count: matched.count, currencies: currencies, inHome: inHome),
      unreadable: book.unreadable)
  }

  private static func section(of expense: ExpenseRecord, sort: ExpenseSort) -> ExpenseSection.Key {
    sort == .largest ? .currency(expense.currency) : .day(expense.occurredOn)
  }

  private static func order(_ expenses: [ExpenseRecord], by sort: ExpenseSort, currencies: [CurrencyCode]) -> [ExpenseRecord] {
    let newestFirst = { (first: ExpenseRecord, second: ExpenseRecord) -> Bool in
      if first.occurredOn != second.occurredOn { return first.occurredOn > second.occurredOn }
      if first.loggedAtMillis != second.loggedAtMillis { return first.loggedAtMillis > second.loggedAtMillis }
      return first.id.uuidString > second.id.uuidString
    }
    switch sort {
    case .newest: return expenses.sorted(by: newestFirst)
    case .oldest: return expenses.sorted { newestFirst($1, $0) }
    case .largest:
      let rank = Dictionary(currencies.enumerated().map { ($1, $0) }) { first, _ in first }
      return expenses.sorted { first, second in
        if first.currency != second.currency {
          let firstRank = rank[first.currency] ?? Int.max
          let secondRank = rank[second.currency] ?? Int.max
          return firstRank != secondRank ? firstRank < secondRank : first.currency.code < second.currency.code
        }
        return first.amountMinor != second.amountMinor ? first.amountMinor > second.amountMinor : newestFirst(first, second)
      }
    }
  }
}
