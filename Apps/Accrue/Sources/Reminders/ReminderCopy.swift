import AccrueCore
import Foundation
import ShadowAppShell

/// A reminder's words, written in the owner's locale when it is scheduled. A `LocalDate` has no zone, so it is placed at UTC and
/// formatted there.
nonisolated enum ReminderCopy {
  static let thread = "\(AppIdentity.accrue.id).reminders.subscription"

  private static let utc = TimeZone(identifier: "UTC") ?? .gmt

  static func request(for reminder: Reminder, locale: Locale = .current) -> ReminderRequest {
    let subscription = reminder.content
    return ReminderRequest(
      identifier: reminder.identifier,
      title: title(subscription.name, fallback: String(localized: "Subscription reminder", table: "Reminders", locale: locale)),
      body: subscriptionBody(dueOn: subscription.dueOn, lead: subscription.lead, amount: subscription.amount, locale: locale),
      fireAt: reminder.fireAt, thread: thread, userInfo: userInfo(reminder.occurrence))
  }

  /// The reminder fires on the day its lead names, so the lead alone says how far off the charge is.
  static func subscriptionBody(dueOn: LocalDate, lead: SubscriptionReminderLead, amount: MoneyAmount, locale: Locale) -> String {
    guard let money = Self.amount(amount, locale: locale) else {
      switch lead {
      case .onDay: return String(localized: "Renews today.", table: "Reminders", locale: locale)
      case .oneDay: return String(localized: "Renews tomorrow.", table: "Reminders", locale: locale)
      case .twoDays, .threeDays, .oneWeek:
        return String(localized: "Renews on \(day(dueOn, locale: locale)).", table: "Reminders", locale: locale)
      }
    }
    switch lead {
    case .onDay: return String(localized: "Renews today for \(money).", table: "Reminders", locale: locale)
    case .oneDay: return String(localized: "Renews tomorrow for \(money).", table: "Reminders", locale: locale)
    case .twoDays, .threeDays, .oneWeek:
      return String(localized: "Renews on \(day(dueOn, locale: locale)) for \(money).", table: "Reminders", locale: locale)
    }
  }

  /// Exact from minor units with the currency's ISO 4217 exponent; nil for a currency this version does not know, whose exponent it cannot tell.
  static func amount(_ amount: MoneyAmount, locale: Locale) -> String? {
    guard let exponent = try? ISO4217.exponent(of: amount.currency) else { return nil }
    let value = Decimal(sign: amount.amountMinor < 0 ? .minus : .plus, exponent: -exponent, significand: Decimal(amount.amountMinor.magnitude))
    return value.formatted(.currency(code: amount.currency.code).locale(locale).precision(.fractionLength(exponent)))
  }

  static func day(_ date: LocalDate, locale: Locale) -> String {
    Date(timeIntervalSince1970: TimeInterval(date.daysSinceEpoch) * 86_400).formatted(
      Date.FormatStyle(locale: locale, timeZone: utc).weekday(.wide).day().month(.wide))
  }

  private static func title(_ name: String, fallback: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : name
  }

  static func userInfo(_ occurrence: ReminderOccurrence) -> [String: String] {
    ["subscription": occurrence.subscription.uuidString.lowercased(), "due": occurrence.dueOn.isoString]
  }

  /// nil for a request this version did not write.
  static func occurrence(in userInfo: [String: String]) -> ReminderOccurrence? {
    guard let subscription = userInfo["subscription"].flatMap(UUID.init(uuidString:)), let due = userInfo["due"].flatMap(LocalDate.init(isoString:)) else { return nil }
    return ReminderOccurrence(subscription: subscription, dueOn: due)
  }
}
