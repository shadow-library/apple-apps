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
  public static func expenseID(for confirmation: CycleConfirmation) -> UUID { expenseID(for: confirmation, attempt: 0) }

  /// A charge taken back leaves its id dead for good, so confirming the cycle again takes the next attempt's.
  private static func expenseID(for confirmation: CycleConfirmation, attempt: Int) -> UUID {
    let cycle = "\(confirmation.subscription.lowercasedString)|\(confirmation.billingDate.isoString)"
    return derivedID(expenseDomain, attempt == 0 ? cycle : "\(cycle)|\(attempt)")
  }

  public static func expense(for confirmation: CycleConfirmation, of subscription: SubscriptionRecord, loggedAtMillis: Int64) -> ExpenseRecord {
    expense(expenseID(for: confirmation), for: confirmation, of: subscription, loggedAtMillis: loggedAtMillis)
  }

  private static func expense(_ id: UUID, for confirmation: CycleConfirmation, of subscription: SubscriptionRecord, loggedAtMillis: Int64) -> ExpenseRecord {
    let seed = ExpenseCycleSeed(subscription: subscription.id, amountMinor: subscription.amountMinor, occurredOn: confirmation.billingDate, category: subscription.category)
    return ExpenseRecord(
      id: id, amountMinor: seed.amountMinor, currency: subscription.currency, occurredOn: seed.occurredOn, category: seed.category, cycle: seed,
      loggedAtMillis: loggedAtMillis)
  }

  /// The same cycle confirmed again, on this device or another, writes nothing and gives nil.
  @discardableResult
  public static func confirm(_ confirmation: CycleConfirmation, loggedAtMillis: Int64, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseRecord? {
    let subscription = try SubscriptionEdits.present(confirmation.subscription, in: transaction)
    let latest = try latestExpense(of: confirmation, in: transaction)
    _ = try BillingTerms(subscription)
    guard !latest.isWritten else { return nil }
    guard try Budgets.live(in: transaction).currencies.contains(subscription.currency) else { throw .currencyNotBudgeted(subscription.currency) }
    let written = self.expense(latest.id, for: confirmation, of: subscription, loggedAtMillis: loggedAtMillis)
    do throws(AccrueRecordError) {
      try written.createKeepingRemovalAndEdits(in: &transaction)
    } catch {
      throw FinanceError(error)
    }
    return written
  }

  /// Takes a confirmation back, so its cycle is due again, only while its expense is exactly as the confirmation wrote it: whatever the owner did to it
  /// since, here or on another device, is kept.
  public static func takeBack(_ confirmation: CycleConfirmation, in transaction: inout WriteTransaction) throws(FinanceError) {
    let latest = try latestExpense(of: confirmation, in: transaction)
    let isUntouched: Bool
    do {
      let entry = try ExpenseRecord.read(id: latest.id, in: transaction).entry
      isUntouched = try entry.map { !$0.isRemoved && $0.record.isUntouchedCharge } ?? false && ExpenseChangeRecord.changes(of: latest.id, in: transaction).isEmpty
    } catch let error as AccrueRecordError {
      throw FinanceError(error)
    } catch let error as StoreError {
      throw FinanceError(error)
    } catch {
      throw .store("\(error)")
    }
    guard isUntouched else { throw .chargeChanged(latest.id) }
    do throws(StoreError) {
      _ = try transaction.purge(ExpenseRecord.ref(latest.id))
    } catch {
      throw FinanceError(error)
    }
  }

  /// The cycle's expense under the first id not taken back: written, or free to write.
  private static func latestExpense(of confirmation: CycleConfirmation, in transaction: borrowing WriteTransaction) throws(FinanceError) -> (id: UUID, isWritten: Bool) {
    var attempt = 0
    do throws(StoreError) {
      while true {
        let id = expenseID(for: confirmation, attempt: attempt)
        let state = try transaction.state(of: ExpenseRecord.ref(id), scope: .vault)
        guard case .purged? = state else { return (id, state != nil) }
        attempt += 1
      }
    } catch {
      throw FinanceError(error)
    }
  }
}

extension ExpenseRecord {
  fileprivate var isUntouchedCharge: Bool {
    guard let cycle else { return false }
    let confirmed = ExpenseRecord(
      id: id, amountMinor: cycle.amountMinor, currency: currency, occurredOn: cycle.occurredOn, category: cycle.category, cycle: cycle, loggedAtMillis: loggedAtMillis,
      loggedZone: loggedZone)
    return self == confirmed
  }
}
