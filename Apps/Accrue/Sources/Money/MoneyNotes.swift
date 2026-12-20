import AccrueCore
import Foundation

/// The screens' sentences that count things, with their plurals in `Money.xcstrings`.
enum MoneyNotes {
  static func daysLogged(_ days: Int) -> String {
    String(localized: "\(days) days logged", table: "Money")
  }

  static func daysLeft(_ days: Int) -> String {
    String(localized: "\(days) days left in the month", table: "Money")
  }

  static func subscriptions(_ overview: MoneyOverview, in currency: CurrencyCode, name: (UUID) -> String?, locale: Locale) -> String {
    let totals = overview.subscriptions(in: currency)
    let active = String(localized: "\(totals.activeCount) active", table: "Money")
    switch totals.highlight {
    case nil:
      return active
    case .next(let id, let due):
      let day = MoneyDates.text(due, locale: locale, showsYear: false)
      guard let name = name(id) else { return [active, String(localized: "next on \(day)", table: "Money")].joined(separator: " · ") }
      return [active, String(localized: "next \(name) on \(day)", table: "Money")].joined(separator: " · ")
    case .overdue(_, _, let count) where count > 1:
      return [active, String(localized: "\(count) charges waiting to be confirmed", table: "Money")].joined(separator: " · ")
    case .overdue(let id, let due, _):
      let day = MoneyDates.text(due, locale: locale, showsYear: false)
      let subject = name(id) ?? String(localized: "A subscription", table: "Money")
      return [active, String(localized: "\(subject) was due \(day)", table: "Money")].joined(separator: " · ")
    }
  }
}
