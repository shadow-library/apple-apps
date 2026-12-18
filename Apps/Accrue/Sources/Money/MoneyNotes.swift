import AccrueCore
import Foundation

/// The screens' sentences that count things, with their plurals in `Money.xcstrings`.
enum MoneyNotes {
  /// Decision 7: what the totals leave out instead of adding it as nothing.
  static func pending(_ pending: PendingConversions) -> String? {
    var parts = [String]()
    if pending.awaitingRate > 0 {
      parts.append(String(localized: "\(pending.awaitingRate) expenses wait for an exchange rate and are left out of these totals.", table: "Money"))
    }
    if pending.unconvertible > 0 {
      parts.append(String(localized: "\(pending.unconvertible) expenses can’t be converted and are left out of these totals.", table: "Money"))
    }
    return parts.isEmpty ? nil : parts.joined(separator: " ")
  }

  static func daysLogged(_ days: Int) -> String {
    String(localized: "\(days) days logged", table: "Money")
  }

  static func daysLeft(_ days: Int) -> String {
    String(localized: "\(days) days left in the month", table: "Money")
  }

  /// Short counts of what a sum left out, for a caption.
  static func leftOut(_ pending: PendingConversions) -> [String] {
    leftOut(awaitingRate: pending.awaitingRate, unconvertible: pending.unconvertible)
  }

  static func leftOut(awaitingRate: Int, unconvertible: Int) -> [String] {
    var parts = [String]()
    if awaitingRate > 0 { parts.append(String(localized: "\(awaitingRate) rate pending", table: "Money")) }
    if unconvertible > 0 { parts.append(String(localized: "\(unconvertible) can’t be converted", table: "Money")) }
    return parts
  }

  static func unconvertedSubscriptions(_ pending: PendingConversions) -> String? {
    guard pending.count > 0 else { return nil }
    let currencies = pending.currencies.map(\.code).joined(separator: "/")
    guard !currencies.isEmpty else { return String(localized: "\(pending.count) not converted", table: "Money") }
    return String(localized: "\(pending.count) not converted — no \(currencies) rate yet", table: "Money")
  }

  static func subscriptions(_ overview: MoneyOverview, name: (UUID) -> String?, locale: Locale) -> String {
    let active = String(localized: "\(overview.subscriptions.activeCount) active", table: "Money")
    if let unconverted = unconvertedSubscriptions(overview.subscriptions.pending) { return [active, unconverted].joined(separator: " · ") }
    switch overview.highlight {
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
