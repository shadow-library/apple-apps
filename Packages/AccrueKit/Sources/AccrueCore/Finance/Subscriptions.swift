import Foundation
import ShadowCore
import ShadowStore

public struct BillingTerms: Hashable, Sendable {
  public let frequency: SubscriptionFrequency
  public let cycle: SubscriptionCycle

  public init(frequency: StoredChoice<SubscriptionFrequency>, customIntervalDays: Int?, billingDay: Int) throws(FinanceError) {
    guard let known = frequency.known else { throw .unknownFrequency(frequency.rawValue) }
    let billing: BillingFrequency
    switch known {
    case .weekly: billing = .weekly
    case .monthly: billing = .monthly
    case .quarterly: billing = .quarterly
    case .yearly: billing = .yearly
    case .custom:
      if let days = customIntervalDays, days <= 0 { throw .customIntervalNotPositive(days) }
      billing = .custom(intervalDays: customIntervalDays)
    }
    do throws(CalendarError) {
      cycle = try SubscriptionCycle(frequency: billing, billingDay: billingDay)
    } catch {
      throw .billingDayOutOfRange(billingDay)
    }
    self.frequency = known
  }

  public init(_ subscription: SubscriptionRecord) throws(FinanceError) {
    try self.init(frequency: subscription.frequency, customIntervalDays: subscription.customIntervalDays, billingDay: subscription.billingDay)
  }

  public func monthlyEquivalentMinor(of amountMinor: Int64) throws(FinanceError) -> Int64 {
    let amount = Int128(amountMinor)
    let monthly: Int128 =
      switch cycle.frequency {
      case .weekly: amount * 52 / 12
      case .monthly: amount
      case .quarterly: amount / 3
      case .yearly: amount / 12
      case .custom(let days): amount * 30 / Int128(days ?? SubscriptionCycle.defaultCustomIntervalDays)
      }
    guard let minor = Int64(exactly: monthly) else { throw .overflow }
    return minor
  }

  public func nextDueDate(after date: LocalDate) throws(FinanceError) -> LocalDate {
    guard let next = cycle.advanceDueDate(from: date) else { throw .dateOutOfRange }
    return next
  }
}

extension SubscriptionRecord {
  public func monthlyEquivalent() throws(FinanceError) -> MoneyAmount {
    MoneyAmount(amountMinor: try BillingTerms(self).monthlyEquivalentMinor(of: amountMinor), currency: currency)
  }
}

/// A subscription cycle the owner confirmed as paid.
public struct CycleConfirmation: Hashable, Sendable {
  public let subscription: UUID
  public let billingDate: LocalDate

  public init(subscription: UUID, billingDate: LocalDate) {
    self.subscription = subscription
    self.billingDate = billingDate
  }

  init(_ seed: ExpenseCycleSeed) {
    self.init(subscription: seed.subscription, billingDate: seed.occurredOn)
  }
}

public struct SubscriptionSchedule: Hashable, Sendable {
  public let nextDue: LocalDate
  public let lastConfirmed: LocalDate?

  public init(subscription: SubscriptionRecord, confirmations: some Sequence<CycleConfirmation>) throws(FinanceError) {
    let terms = try BillingTerms(subscription)
    let latest = confirmations.filter { $0.subscription == subscription.id }.map(\.billingDate).max()
    lastConfirmed = latest
    guard let latest, latest >= subscription.anchorOn else {
      nextDue = subscription.anchorOn
      return
    }
    nextDue = try terms.nextDueDate(after: latest)
  }
}

public enum SubscriptionCycles {
  public static let expenseDomain = "com.shadow.library.accruecore.subscription-cycle-expense"

  /// The same on every device, so two devices confirming one cycle write one expense.
  public static func expenseID(for confirmation: CycleConfirmation) -> UUID {
    derivedID(expenseDomain, "\(confirmation.subscription.lowercasedString)|\(confirmation.billingDate.isoString)")
  }

  public static func expense(for confirmation: CycleConfirmation, of subscription: SubscriptionRecord, loggedAtMillis: Int64) -> ExpenseRecord {
    let seed = ExpenseCycleSeed(subscription: subscription.id, amountMinor: subscription.amountMinor, occurredOn: confirmation.billingDate, category: subscription.category)
    return ExpenseRecord(
      id: expenseID(for: confirmation), amountMinor: seed.amountMinor, currency: subscription.currency, occurredOn: seed.occurredOn, category: seed.category,
      cycle: seed, loggedAtMillis: loggedAtMillis)
  }

  /// The same cycle confirmed again, on this device or another, writes nothing and gives nil.
  @discardableResult
  public static func confirm(_ confirmation: CycleConfirmation, loggedAtMillis: Int64, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseRecord? {
    let subscription = try SubscriptionEdits.present(confirmation.subscription, in: transaction)
    let existing: EntityState?
    do throws(StoreError) {
      existing = try transaction.state(of: ExpenseRecord.ref(expenseID(for: confirmation)), scope: .vault)
    } catch {
      throw FinanceError(error)
    }
    _ = try BillingTerms(subscription)
    guard existing == nil else { return nil }
    guard try Budgets.live(in: transaction).currencies.contains(subscription.currency) else { throw .currencyNotBudgeted(subscription.currency) }
    let written = self.expense(for: confirmation, of: subscription, loggedAtMillis: loggedAtMillis)
    do throws(AccrueRecordError) {
      try written.createKeepingRemovalAndEdits(in: &transaction)
    } catch {
      throw FinanceError(error)
    }
    return written
  }
}
