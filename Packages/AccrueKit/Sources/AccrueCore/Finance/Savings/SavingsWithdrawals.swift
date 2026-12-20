import Foundation
import ShadowCore
import ShadowStore

/// The checks `ExpenseEdits` runs on the part of an expense paid from savings and the goal it buys, against the vault as the write sees it on the
/// account's day. They run when the expense is written, never against an earlier day's thresholds.
///
/// - The part is above zero and at most the amount, checked whenever either moves.
/// - A goal named afresh, or one whose purchase draws more, must be in the expense's currency, active and out of its cooling-off: created at least `SavingsRules.coolingOffDays`
///   before both the expense's date and today, so dating the purchase ahead does not shorten it.
/// - A new or larger draw that buys no goal must be a one-off: the whole amount at least `BudgetBook.oneOffThreshold(of:on:today:)`; a budget without a
///   threshold is refused.
/// - A new or larger draw must fit what the savings in its currency have available, its own earlier draw put back first.
///
/// A draw that stays or falls, with the goal unchanged (a refund, an edit of the note), is checked no further, so an expense that drew in an earlier
/// month never becomes unsaveable.
enum SavingsWithdrawals {
  static func check(_ edited: ExpenseRecord, replacing current: ExpenseRecord?, today: LocalDate, in transaction: borrowing WriteTransaction) throws(FinanceError) {
    let draw = edited.savingsPortionMinor
    if edited.fromSavingsMinor != current?.fromSavingsMinor || edited.amountMinor != current?.amountMinor, let part = edited.fromSavingsMinor {
      guard part > 0 else { throw .savingsNotPositive(part) }
      guard part <= edited.amountMinor else { throw .savingsExceedsAmount(savings: part, amount: edited.amountMinor) }
    }
    let earlier = current?.savingsPortionMinor ?? 0
    let raised = draw > earlier
    let goalMoved = edited.goal != current?.goal
    let checksGoal = edited.goal != nil && (goalMoved || raised)
    guard checksGoal || (draw > 0 && (raised || goalMoved)) else { return }
    let (book, subscriptions) = try transaction.reads { source throws(AccrueReadError) in
      (try SavingsBook.load(from: source), try subscriptions(in: source))
    }
    if checksGoal, let goal = edited.goal {
      try checkGoal(goal, currency: edited.currency, buyingOn: edited.occurredOn, today: today, book: book)
    } else if draw > 0 {
      try checkOneOff(edited, today: today, book: book, subscriptions: subscriptions)
    }
    if raised { try checkAvailable(edited, draw: draw, today: today, book: book) }
  }

  private static func subscriptions(in transaction: ReadTransaction) throws(AccrueReadError) -> [UUID: SubscriptionRecord] {
    do throws(StoreError) {
      return Dictionary(try ReadSources.listing(SubscriptionRecord.self, in: transaction).records.map { ($0.id, $0) }) { first, _ in first }
    } catch {
      throw AccrueReadError(error)
    }
  }

  private static func checkGoal(_ id: UUID, currency: CurrencyCode, buyingOn date: LocalDate, today: LocalDate, book: SavingsBook) throws(FinanceError) {
    guard let goal = book.goals.first(where: { $0.id == id }) else { throw .goalAbsent(id) }
    guard goal.currency == currency else { throw .currencyMismatch(currency, goal.currency) }
    guard goal.state == .known(.active) else { throw .goalNotActive(id) }
    guard let buyFrom = goal.createdOn.adding(days: SavingsRules.coolingOffDays) else { throw .dateOutOfRange }
    guard min(date, today) >= buyFrom else { throw .coolingOffNotMet(buyFrom: buyFrom) }
  }

  private static func checkOneOff(_ expense: ExpenseRecord, today: LocalDate, book: SavingsBook, subscriptions: [UUID: SubscriptionRecord]) throws(FinanceError) {
    let budgets = book.budgets.assignments.budgets
    guard let assigned = BudgetAssignment.assign(expense, subscriptions: subscriptions, among: budgets), let budget = budgets.budget(assigned.budget) else {
      throw .currencyNotBudgeted(expense.currency)
    }
    let threshold = book.budgets.oneOffThreshold(of: budget, on: expense.occurredOn, today: today).minor
    guard let threshold, expense.amountMinor >= threshold else { throw .notOneOff(thresholdMinor: threshold) }
  }

  private static func checkAvailable(_ expense: ExpenseRecord, draw: Int64, today: LocalDate, book: SavingsBook) throws(FinanceError) {
    let available = SavingsBalance.make(book, currency: expense.currency, today: today, excluding: expense.id)
    guard Int128(draw) <= available.headroom else { throw .savingsInsufficient(availableMinor: available.availableMinor) }
  }
}
