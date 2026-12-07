import Foundation

/// The currency a new expense starts in: a live trip's covering its date, else the one most used by the expenses that are not a subscription's charge
/// dated in the `recentDays` up to it (ties going to home, then by code), else home; one not offered gives home.
public struct ExpenseDefaults: Sendable, Equatable {
  public static let recentDays = 30

  struct Trip: Sendable, Equatable {
    let span: DateSpan
    let currency: CurrencyCode
  }

  struct Use: Sendable, Equatable {
    let date: LocalDate
    let currency: CurrencyCode
  }

  let home: CurrencyCode
  let trips: [Trip]
  let uses: [Use]

  public init(home: CurrencyCode, budgets: Budgets, expenses: [ExpenseRecord]) {
    self.home = home
    trips = budgets.live.compactMap { budget in
      guard case .trip(let from, let through) = budget.record.period, let span = DateSpan(start: from, end: through) else { return nil }
      return Trip(span: span, currency: budget.currency)
    }
    uses = expenses.filter { $0.cycle == nil }.map { Use(date: $0.occurredOn, currency: $0.currency) }
  }

  public func currency(on date: LocalDate, offered: [CurrencyCode]) -> CurrencyCode {
    let chosen = trips.first { $0.span.contains(date) }?.currency ?? mostUsed(through: date) ?? home
    return offered.contains(chosen) ? chosen : home
  }

  private func mostUsed(through date: LocalDate) -> CurrencyCode? {
    guard let window = DateSpan.trailing(Self.recentDays, endingOn: date) else { return nil }
    var counts = [CurrencyCode: Int]()
    for use in uses where window.contains(use.date) { counts[use.currency, default: 0] += 1 }
    return counts.max { first, second in
      if first.value != second.value { return first.value < second.value }
      if (first.key == home) != (second.key == home) { return second.key == home }
      return first.key.code > second.key.code
    }?.key
  }
}
