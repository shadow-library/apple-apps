import Foundation
import ShadowStore

/// The only writer of subscriptions, in the caller's write; `SubscriptionCycles` writes the expense of a confirmed cycle.
public enum SubscriptionEdits {
  public static func create(_ subscription: SubscriptionRecord, in transaction: inout WriteTransaction) throws(FinanceError) {
    try check(subscription, replacing: nil, in: transaction)
    try written { () throws(AccrueRecordError) in _ = try subscription.create(in: &transaction) }
  }

  /// `false`, writing nothing, when the change moves no field.
  @discardableResult
  public static func update(_ id: UUID, in transaction: inout WriteTransaction, _ change: (inout SubscriptionRecord) -> Void) throws(FinanceError) -> Bool {
    let current = try present(id, in: transaction)
    var edited = current
    change(&edited)
    guard edited != current else { return false }
    try check(edited, replacing: current, in: transaction)
    let updated = edited
    try written { () throws(AccrueRecordError) in try SubscriptionRecord.edit(id: id, in: &transaction) { $0 = updated } }
    return true
  }

  /// Its confirmed cycles' expenses stay. The note, the owner's words, is cleared, as `ExpenseEdits.delete` clears an expense's.
  public static func delete(_ id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) {
    _ = try present(id, in: transaction)
    try written { () throws(AccrueRecordError) in
      try SubscriptionRecord.edit(id: id, in: &transaction) { $0.note = nil }
      try SubscriptionRecord.remove(SubscriptionRecord.ref(id), in: &transaction)
    }
  }

  private static func check(_ subscription: SubscriptionRecord, replacing current: SubscriptionRecord?, in transaction: borrowing WriteTransaction)
    throws(FinanceError)
  {
    _ = try BillingTerms(subscription)
    if subscription.amountMinor != current?.amountMinor { try AmountLimits.check(subscription.amountMinor, currency: subscription.currency, requiresPositive: true) }
    guard subscription.currency != current?.currency else { return }
    guard try Budgets.live(in: transaction).currencies.contains(subscription.currency) else { throw .currencyNotBudgeted(subscription.currency) }
  }

  static func present(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> SubscriptionRecord {
    let reading: AccrueReading<AccrueEntry<SubscriptionRecord>>
    do throws(StoreError) {
      reading = try SubscriptionRecord.read(id: id, in: transaction)
    } catch {
      throw FinanceError(error)
    }
    switch reading {
    case .readable(let entry) where !entry.isRemoved: return entry.record
    case .readable, .absent: throw .subscriptionAbsent(id)
    case .unreadable: throw .unreadable(SubscriptionRecord.ref(id))
    }
  }

  private static func written(_ body: () throws(AccrueRecordError) -> Void) throws(FinanceError) {
    do throws(AccrueRecordError) {
      try body()
    } catch {
      throw FinanceError(error)
    }
  }
}
