import Foundation

/// The currency a new expense starts in: a trip's covering its date, else `monthlyCurrency(on:)`. Always one a budget counts on that date.
public struct ExpenseDefaults: Sendable, Equatable {
  public static let recentDays = 30

  struct Use: Sendable, Equatable {
    let date: LocalDate
    let currency: CurrencyCode
  }

  let budgets: Budgets
  let uses: [Use]

  public init(budgets: Budgets, expenses: [ExpenseRecord]) {
    self.budgets = budgets
    uses = expenses.filter { $0.cycle == nil }.map { Use(date: $0.occurredOn, currency: $0.currency) }
  }

  /// Nil when no budget covers `date`.
  public func currency(on date: LocalDate) -> CurrencyCode? {
    if let trip = budgets.live.first(where: { !$0.isMonthly && $0.covers(date) }) { return trip.currency }
    return monthlyCurrency(on: date)
  }

  /// The monthly budgets' currency most used by the expenses that are not a subscription's charge dated in the `recentDays` up to `date` (ties going to the
  /// budget created first), else the first one's. A trip doesn't change it.
  public func monthlyCurrency(on date: LocalDate) -> CurrencyCode? {
    mostUsed(through: date) ?? budgets.currencies.first
  }

  private func mostUsed(through date: LocalDate) -> CurrencyCode? {
    guard let window = DateSpan.trailing(Self.recentDays, endingOn: date) else { return nil }
    let counts = Dictionary(uses.filter { window.contains($0.date) }.map { ($0.currency, 1) }, uniquingKeysWith: +)
    return budgets.currencies.enumerated().filter { counts[$0.element] != nil }.max { first, second in
      let (a, b) = (counts[first.element, default: 0], counts[second.element, default: 0])
      return a != b ? a < b : first.offset > second.offset
    }?.element
  }
}
