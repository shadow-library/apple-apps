import Foundation
import ShadowStore

/// Everything a reminder plan reads. It holds no instant: the plan applies `now` to it.
public struct ReminderSources: Sendable, Equatable {
  struct Confirmed: Sendable, Equatable {
    let occurrence: ReminderOccurrence
    let atMillis: Int64
  }

  let zone: AccountZone
  let reminders: [SubscriptionReminder]
  let confirmed: [Confirmed]

  /// Only a subscription's open cycle is reminded: the next one opens when the owner confirms this one. A subscription whose terms this version cannot
  /// read has no reminder.
  public static func load(in transaction: ReadTransaction) throws(AccrueReadError) -> ReminderSources {
    do throws(StoreError) {
      let zone = try AccountZone.load(in: transaction)
      let reminded = try ReadSources.listing(SubscriptionRecord.self, in: transaction).records.filter { $0.active && $0.reminderEnabled }
      guard !reminded.isEmpty else { return ReminderSources(zone: zone, reminders: [], confirmed: []) }
      let ids = Set(reminded.map(\.id))
      let cycles = try ExpenseRecord.listing(in: transaction).entries.map(\.record).compactMap { expense -> (CycleConfirmation, Int64)? in
        guard let seed = expense.cycle, ids.contains(seed.subscription) else { return nil }
        return (CycleConfirmation(seed), expense.loggedAtMillis)
      }
      let confirmations = cycles.map(\.0)
      return ReminderSources(
        zone: zone, reminders: reminded.compactMap { reminder(for: $0, confirmations: confirmations) }.sorted { $0.subscription.uuidString < $1.subscription.uuidString },
        confirmed: cycles.map { Confirmed(occurrence: ReminderOccurrence(subscription: $0.subscription, dueOn: $0.billingDate), atMillis: $1) })
    } catch {
      throw AccrueReadError(error)
    }
  }

  private static func reminder(for subscription: SubscriptionRecord, confirmations: [CycleConfirmation]) -> SubscriptionReminder? {
    guard let lead = subscription.reminderLead.known, let schedule = try? SubscriptionSchedule(subscription: subscription, confirmations: confirmations) else { return nil }
    return SubscriptionReminder(
      subscription: subscription.id, name: subscription.name, dueOn: schedule.nextDue,
      amount: MoneyAmount(amountMinor: subscription.amountMinor, currency: subscription.currency), lead: lead)
  }
}
