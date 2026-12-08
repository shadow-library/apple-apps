import Foundation
import ShadowCore

/// An expense against the budget it counts in, when that budget keeps another currency: the amount it counts as, or, until its day's rate is
/// published, an estimate at the newest earlier rates that nothing counts.
public struct ExpenseInBudget: Hashable, Sendable {
  public enum Amount: Hashable, Sendable {
    case converted(Int64)
    case estimated(Int64)
    case awaitingRate
    case unconvertible
  }

  public let budget: UUID
  public let currency: CurrencyCode
  public let amount: Amount

  public init(budget: UUID, currency: CurrencyCode, amount: Amount) {
    self.budget = budget
    self.currency = currency
    self.amount = amount
  }

  /// Still waiting for its day's rate, with or without an estimate.
  public var isAwaitingRate: Bool {
    switch amount {
    case .estimated, .awaitingRate: true
    case .converted, .unconvertible: false
    }
  }

  /// Nil when the expense is in its budget's currency, so there is nothing to convert.
  public static func make(_ expense: ExpenseRecord, budget: LiveBudget, converter: BudgetConverter) -> ExpenseInBudget? {
    make(expense, budget: budget.id, currency: budget.currency, converter: converter)
  }

  static func make(_ expense: ExpenseRecord, budget: UUID, currency: CurrencyCode, converter: BudgetConverter) -> ExpenseInBudget? {
    guard expense.currency != currency else { return nil }
    let amount: Amount =
      switch converter.amount(of: expense, in: currency) {
      case .converted(let minor): .converted(minor)
      case .unconvertible: .unconvertible
      case .awaitingRate: converter.estimate(of: expense, in: currency).map(Amount.estimated) ?? .awaitingRate
      }
    return ExpenseInBudget(budget: budget, currency: currency, amount: amount)
  }
}

extension BudgetBook {
  /// The live expense against the budget it counts in, Home in the account's currency until its record is written; nil when it is in that budget's
  /// currency, is not live, or the vault has no settings yet.
  public func inBudget(_ expense: ExpenseRecord) -> ExpenseInBudget? {
    guard let converter, let assignment = assignments.assignments[expense.id] else { return nil }
    let budgets = assignments.budgets
    let currency = budgets.budget(assignment.budget)?.currency ?? (assignment.budget == HomeBudget.id ? budgets.homeCurrency : nil)
    guard let currency else { return nil }
    return ExpenseInBudget.make(expense, budget: assignment.budget, currency: currency, converter: converter)
  }
}
