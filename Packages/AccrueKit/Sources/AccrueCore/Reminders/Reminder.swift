import Foundation
import ShadowCore

/// A subscription's open cycle, reminded on the day its lead names; the app writes the words.
public struct SubscriptionReminder: Sendable, Hashable {
  public let subscription: UUID
  public let name: String
  public let dueOn: LocalDate
  public let amount: MoneyAmount
  public let lead: SubscriptionReminderLead

  public var occurrence: ReminderOccurrence { ReminderOccurrence(subscription: subscription, dueOn: dueOn) }

  fileprivate var fingerprint: [String] { [name, String(amount.amountMinor), amount.currency.code, lead.rawValue] }
}

/// The cycle a reminder is about. The app keeps it beside each request, and `ReminderPlan.settled` names it.
public struct ReminderOccurrence: Sendable, Hashable, Identifiable {
  public static let idDomain = "com.shadow.library.accruecore.reminder-occurrence"

  public let subscription: UUID
  public let dueOn: LocalDate

  public init(subscription: UUID, dueOn: LocalDate) {
    self.subscription = subscription
    self.dueOn = dueOn
  }

  public var id: UUID { derivedID(Self.idDomain, "\(subscription.lowercasedString)|\(dueOn.isoString)") }
}

/// One local notification to schedule. `identifier` binds the cycle, the fire instant and the content, so an edited lead, name or amount yields a new
/// identifier and `ReminderPlan.diff(against:)` replaces the pending request.
public struct Reminder: Sendable, Hashable, Identifiable {
  public static let identifierPrefix = "com.shadow.library.accruecore.reminder."
  public static let requestDomain = "com.shadow.library.accruecore.reminder-request"

  public let identifier: String
  public let fireAtMillis: Int64
  public let content: SubscriptionReminder

  init(fireAtMillis: Int64, content: SubscriptionReminder) {
    let parts = [content.occurrence.id.lowercasedString, String(fireAtMillis)] + content.fingerprint
    identifier = Self.identifierPrefix + derivedID(Self.requestDomain, parts.map { "\($0.utf8.count):\($0)" }.joined()).lowercasedString
    self.fireAtMillis = fireAtMillis
    self.content = content
  }

  public var id: String { identifier }
  public var occurrence: ReminderOccurrence { content.occurrence }
  public var fireAt: Date { Date(timeIntervalSince1970: TimeInterval(fireAtMillis) / 1000) }
}
