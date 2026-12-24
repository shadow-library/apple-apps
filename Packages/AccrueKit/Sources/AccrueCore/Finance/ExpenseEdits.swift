import Foundation
import ShadowCore
import ShadowStore

/// How much of an expense a refund returns, in minor units of the expense's currency.
public enum RefundAmount: Sendable, Hashable {
  case full
  case partial(Int64)
}

/// What `ExpenseEdits.delete` took away for good, so `restore` can write it back.
public struct DeletedExpense: Sendable, Equatable {
  public let expense: ExpenseRecord
  let changes: [StoredExpenseChange]

  /// The deletion purged the receipt with its photo.
  public var canRestore: Bool { expense.receipt == nil }
}

/// The only writer of expenses, in the caller's write. `today` is the account's day.
public enum ExpenseEdits {
  /// For a caller that uses the same id on every attempt: an existing entity, a removed or unreadable one included, keeps that id and nothing is written.
  public static func createIfAbsent(_ expense: ExpenseRecord, today: LocalDate, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseRecord? {
    guard case .absent = try reading(expense.id, in: transaction) else { return nil }
    return try create(expense, today: today, keepingRemoval: true, in: &transaction)
  }

  /// Creates the expense, refusing an amount of zero or past `AmountLimits` (an id held as a deleted expense comes back as it was, zero included), a
  /// currency no live budget counts on its date, and a part paid from savings or a goal `SavingsWithdrawals` does not admit. An id already held as a
  /// deleted expense is created again, whatever budgets are left: its fields take the new values, but the currency must be the one it was first written
  /// with, and it keeps its first logging time and zone and cycle seed, which never change. It comes back without the receipt it had: the deletion purged that receipt's record.
  @discardableResult
  public static func create(_ expense: ExpenseRecord, today: LocalDate, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseRecord {
    try create(expense, today: today, keepingRemoval: false, in: &transaction)
  }

  private static func create(_ expense: ExpenseRecord, today: LocalDate, keepingRemoval: Bool, in transaction: inout WriteTransaction) throws(FinanceError)
    -> ExpenseRecord
  {
    let ref = ExpenseRecord.ref(expense.id)
    let written: ExpenseRecord
    try SavingsWithdrawals.check(expense, replacing: nil, today: today, in: transaction)
    switch try reading(expense.id, in: transaction) {
    case .absent:
      try checkLimits(of: expense, replacing: nil, requiresPositive: true)
      try checkBudgeted(expense, in: transaction)
      try record { () throws(AccrueRecordError) in
        if keepingRemoval { try expense.createKeepingRemoval(in: &transaction) } else { try expense.create(in: &transaction) }
      }
      written = expense
    case .unreadable:
      throw .unreadable(ref)
    case .readable(let entry):
      guard entry.isRemoved else { throw .expenseExists(expense.id) }
      guard entry.record.currency == expense.currency else { throw .expenseFieldFixed(ExpenseField.currency.rawValue) }
      try checkLimits(of: expense, replacing: nil, requiresPositive: false)
      var recreated = expense
      recreated.loggedAtMillis = entry.record.loggedAtMillis
      recreated.loggedZone = entry.record.loggedZone
      recreated.cycle = entry.record.cycle
      if recreated.receipt == entry.record.receipt { recreated.receipt = nil }
      let restored = recreated
      try record { () throws(AccrueRecordError) in
        try ExpenseRecord.restore(ref, in: &transaction)
        try ExpenseRecord.edit(ref, in: &transaction) { $0 = restored }
      }
      written = restored
    }
    try record { () throws(AccrueRecordError) in _ = try ExpenseChangeRecord.purge(expense: expense.id, in: &transaction) }
    return written
  }

  /// `nil`, writing nothing, when the change moves nothing.
  @discardableResult
  public static func update(
    _ id: UUID, at moment: EditMoment, in transaction: inout WriteTransaction, _ change: (inout ExpenseRecord) throws(AccrueRecordError) -> Void
  ) throws(FinanceError) -> ExpenseRecord? {
    try apply(id, reason: nil, changeID: UUID(), at: moment, in: &transaction, change)
  }

  /// Moves the amount to what is left after the refund and returns the part paid from savings that no longer fits to savings; the change record carries
  /// `reason: .refund`. A full refund leaves the expense at zero, kept and shown as refunded; a partial one that equals the amount is a full one. The
  /// expense's date and budget stay, so the refund reduces the month the expense was counted in.
  @discardableResult
  public static func refund(_ id: UUID, amount: RefundAmount, changeID: UUID = UUID(), at moment: EditMoment, in transaction: inout WriteTransaction)
    throws(FinanceError) -> ExpenseRecord
  {
    let current = try present(id, in: transaction)
    guard current.amountMinor > 0 else { throw .nothingToRefund(id) }
    let remaining: Int64
    switch amount {
    case .full:
      remaining = 0
    case .partial(let refunded):
      guard refunded > 0 else { throw .refundNotPositive(refunded) }
      guard refunded <= current.amountMinor else { throw .refundExceedsAmount(refund: refunded, amount: current.amountMinor) }
      remaining = current.amountMinor - refunded
    }
    let refunded = try apply(id, reason: .refund, changeID: changeID, at: moment, in: &transaction) { expense throws(AccrueRecordError) in
      expense.amountMinor = remaining
      guard let fromSavings = expense.fromSavingsMinor else { return }
      let clamped = min(fromSavings, remaining)
      expense.fromSavingsMinor = clamped > 0 ? clamped : nil
    }
    guard let refunded else { preconditionFailure("a refund of a positive amount moves the amount") }
    return refunded
  }

  private static func apply(
    _ id: UUID, reason: ExpenseChangeReason?, changeID: UUID, at moment: EditMoment, in transaction: inout WriteTransaction,
    _ change: (inout ExpenseRecord) throws(AccrueRecordError) -> Void
  ) throws(FinanceError) -> ExpenseRecord? {
    let current = try present(id, in: transaction)
    var edited = current
    try record { () throws(AccrueRecordError) in try change(&edited) }
    if let field = fixedField(moved: current, to: edited) { throw .expenseFieldFixed(field.rawValue) }
    let changes = ExpenseFieldChange.changes(from: current, to: edited)
    guard !changes.isEmpty else { return nil }
    if edited.occurredOn != current.occurredOn || edited.budget != current.budget { try checkPeriodMove(from: current, to: edited, in: transaction) }
    try SavingsWithdrawals.check(edited, replacing: current, today: moment.today, in: transaction)
    try checkLimits(of: edited, replacing: current, requiresPositive: reason == nil)
    let updated = edited
    try record { () throws(AccrueRecordError) in
      try ExpenseRecord.edit(id: id, in: &transaction) { $0 = updated }
      try ExpenseChangeRecord(id: changeID, expense: id, atMillis: moment.instantMillis, changes: changes, reason: reason.map { .known($0) }).append(in: &transaction)
    }
    return updated
  }

  @discardableResult
  public static func delete(_ id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) -> DeletedExpense {
    let expense = try present(id, in: transaction)
    let receipt = expense.receipt
    var changes = [StoredExpenseChange]()
    try record { () throws(AccrueRecordError) in
      try ExpenseRecord.edit(id: id, in: &transaction) { expense in
        expense.note = nil
        expense.merchant = nil
      }
      try ExpenseRecord.remove(ExpenseRecord.ref(id), in: &transaction)
      changes = try ExpenseChangeRecord.purge(expense: id, in: &transaction)
      if let receipt { try ReceiptRecord.purge(receipt, in: &transaction) }
    }
    return DeletedExpense(expense: expense, changes: changes)
  }

  /// Undoes `delete`: the expense returns with its refunds and edit history, and anything another device changed meanwhile stays. The fields the deletion
  /// left alone are not written, and a note or merchant edited since is the edited one. A purged change's id is dead, so each change returns under an id derived from it.
  @discardableResult
  public static func restore(_ deleted: DeletedExpense, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseRecord {
    let id = deleted.expense.id
    guard deleted.canRestore else { throw .expenseFieldFixed(ExpenseField.receipt.rawValue) }
    guard case .readable(let entry) = try reading(id, in: transaction) else { throw .expenseAbsent(id) }
    var restored = entry.record
    if restored.note == nil { restored.note = deleted.expense.note }
    if restored.merchant == nil { restored.merchant = deleted.expense.merchant }
    try record { () throws(AccrueRecordError) in
      for change in try ExpenseChangeRecord.changes(of: id, in: transaction).flatMap(\.changes) {
        switch change {
        case .note(_, let note): restored.note = note
        case .merchant(_, let merchant): restored.merchant = merchant
        default: continue
        }
      }
      let written = restored
      try ExpenseRecord.restore(ExpenseRecord.ref(id), in: &transaction)
      try ExpenseRecord.edit(id: id, in: &transaction) { $0 = written }
      for change in deleted.changes { try change.restore(in: &transaction) }
    }
    return restored
  }

  /// Gives an expense without a receipt the one saved in the same write. No change record: the history only names fields it can compare.
  @discardableResult
  public static func attach(receipt: UUID, to id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseRecord {
    var expense = try present(id, in: transaction)
    guard expense.receipt == nil else { throw .expenseFieldFixed(ExpenseField.receipt.rawValue) }
    expense.receipt = receipt
    try record { () throws(AccrueRecordError) in try ExpenseRecord.edit(id: id, in: &transaction) { $0.receipt = receipt } }
    return expense
  }

  /// The closed period the expense falls in, where saving it changes neither the budget's figures nor what the close put in savings.
  public static func closedPeriod(of expense: ExpenseRecord, subscriptionOverride: UUID?, budgets: Budgets, closed: Set<PeriodCloseKey>) -> PeriodCloseKey? {
    guard let key = try? closeKey(of: expense, subscriptionOverride: subscriptionOverride, budgets: budgets), closed.contains(key) else { return nil }
    return key
  }

  /// Refuses, as `update` does, an edit that would take the expense out of every budget or into another budget period that has closed; `subscriptionOverride` is the budget
  /// its subscription names, for a cycle's expense. Moving within one period, or out of a closed one, is allowed: a close froze what it counted.
  public static func checkPeriod(
    of edited: ExpenseRecord, replacing current: ExpenseRecord, subscriptionOverride: UUID?, budgets: Budgets, closed: Set<PeriodCloseKey>
  ) throws(FinanceError) {
    let before = try closeKey(of: current, subscriptionOverride: subscriptionOverride, budgets: budgets)
    guard let target = try closeKey(of: edited, subscriptionOverride: subscriptionOverride, budgets: budgets) else {
      guard before == nil else { throw .currencyNotBudgeted(edited.currency) }
      return
    }
    guard closed.contains(target), target != before else { return }
    throw .periodClosed(periodStart: target.periodStart)
  }

  private static func closeKey(of expense: ExpenseRecord, subscriptionOverride: UUID?, budgets: Budgets) throws(FinanceError) -> PeriodCloseKey? {
    let spending = BudgetAssignment.Spending(expense, subscriptionOverride: subscriptionOverride)
    let assigned = BudgetAssignment.assign(currency: expense.currency, occurredOn: expense.occurredOn, spending: spending, override: expense.budget, among: budgets)
    guard let assigned else { return nil }
    guard let period = budgets.budget(assigned.budget)?.period(containing: expense.occurredOn) else { throw .dateOutOfRange }
    return PeriodCloseKey(budget: assigned.budget, periodStart: period.start)
  }

  private static func checkPeriodMove(from current: ExpenseRecord, to edited: ExpenseRecord, in transaction: borrowing WriteTransaction) throws(FinanceError) {
    let book = try BudgetBook.reading(transaction)
    let override = current.cycle.flatMap { book.assignments.subscriptions[$0.subscription]?.budget }
    try checkPeriod(of: edited, replacing: current, subscriptionOverride: override, budgets: book.assignments.budgets, closed: Set(book.closes.keys))
  }

  private static func checkLimits(of expense: ExpenseRecord, replacing current: ExpenseRecord?, requiresPositive: Bool) throws(FinanceError) {
    if expense.amountMinor != current?.amountMinor { try AmountLimits.check(expense.amountMinor, currency: expense.currency, requiresPositive: requiresPositive) }
  }

  private static func checkBudgeted(_ expense: ExpenseRecord, in transaction: borrowing WriteTransaction) throws(FinanceError) {
    guard try Budgets.live(in: transaction).currencies(on: expense.occurredOn).contains(expense.currency) else { throw .currencyNotBudgeted(expense.currency) }
  }

  private static func fixedField(moved before: ExpenseRecord, to after: ExpenseRecord) -> ExpenseField? {
    if before.currency != after.currency { return .currency }
    if before.receipt != after.receipt { return .receipt }
    if before.loggedAtMillis != after.loggedAtMillis { return .loggedAtMillis }
    if before.loggedZone != after.loggedZone { return .loggedZone }
    if before.cycle != after.cycle { return .cycle }
    return nil
  }

  private static func present(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> ExpenseRecord {
    switch try reading(id, in: transaction) {
    case .readable(let entry) where !entry.isRemoved: return entry.record
    case .readable, .absent: throw .expenseAbsent(id)
    case .unreadable: throw .unreadable(ExpenseRecord.ref(id))
    }
  }

  private static func reading(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> AccrueReading<AccrueEntry<ExpenseRecord>> {
    do throws(StoreError) {
      return try ExpenseRecord.read(id: id, in: transaction)
    } catch {
      throw FinanceError(error)
    }
  }

  private static func record(_ body: () throws(AccrueRecordError) -> Void) throws(FinanceError) {
    do throws(AccrueRecordError) {
      try body()
    } catch {
      throw FinanceError(error)
    }
  }
}
