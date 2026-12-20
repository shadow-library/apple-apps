import Foundation
import ShadowCore
import ShadowStore

/// What an import wrote, which is what undoing it takes back.
public struct ExpenseImportResult: Sendable, Hashable {
  public let expenses: [UUID]
  public let budgets: [UUID]
}

public enum ExpenseImporter {
  public static func plan(_ file: ExpenseImportFile, in store: VaultStore) async throws -> ExpenseImportPlan {
    try await store.read { transaction in try ExpenseImportPlan.make(file, in: transaction) }
  }

  /// The instructions for a coding agent, with the owner's own currencies and categories.
  public static func guide(today: LocalDate, in store: VaultStore) async throws -> String {
    try await store.read { transaction in
      let categories = try MoneyBook.load(from: transaction).categoryEntries.filter { !$0.isArchived }
      return ExpenseImportGuide.text(today: today, currencies: try Budgets.live(in: transaction).currencies, categories: categories)
    }
  }

  /// Writes what `choices` select, all or nothing, and first the monthly budgets they start. The plan is made again from the vault as this write finds it.
  public static func apply(_ file: ExpenseImportFile, choices: ExpenseImportChoices, zone: String?, at moment: EditMoment, in transaction: inout WriteTransaction)
    throws(FinanceError) -> ExpenseImportResult
  {
    let plan = try ExpenseImportPlan.make(file, in: transaction)
    let selected = plan.selected(choices)
    let started = Set(selected.filter(\.needsBudget).map(\.row.currency))
    var budgets = [UUID]()
    for currency in plan.currenciesNeedingBudget where started.contains(currency) {
      let id = try BudgetEdits.monthlyID(for: currency, in: transaction)
      try BudgetEdits.create(BudgetDraft(currency: currency, period: .monthly), id: id, today: moment.today, in: &transaction)
      budgets.append(id)
    }
    for item in selected {
      let expense = ExpenseRecord(
        id: item.id, amountMinor: item.row.amountMinor, currency: item.row.currency, occurredOn: item.row.date, category: item.category, merchant: item.row.merchant,
        note: item.row.note, loggedAtMillis: moment.instantMillis, loggedZone: zone)
      try ExpenseEdits.create(expense, today: moment.today, in: &transaction)
    }
    return ExpenseImportResult(expenses: selected.map(\.id), budgets: budgets)
  }

  /// Deletes the import's expenses still there, and each budget it started that nothing else uses and the owner has not set up since.
  public static func undo(_ result: ExpenseImportResult, today: LocalDate, in transaction: inout WriteTransaction) throws(FinanceError) {
    let imported = Set(result.expenses)
    let book = try BudgetAssignments.load(from: transaction)
    for expense in book.expenses where imported.contains(expense.id) { try ExpenseEdits.delete(expense.id, in: &transaction) }

    let goals: [CurrencyCode]
    do throws(StoreError) {
      goals = try SavingsGoalRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record.currency)
    } catch {
      throw FinanceError(error)
    }
    let used = Set(goals).union(book.expenses.filter { !imported.contains($0.id) }.map(\.currency)).union(book.subscriptions.values.map(\.currency))
    for id in result.budgets {
      guard let budget = book.budgets.budget(id)?.record, !used.contains(budget.currency) else { continue }
      guard budget == BudgetRecord(id: id, currency: budget.currency, period: .monthly, createdOn: budget.createdOn) else { continue }
      try BudgetEdits.delete(id, today: today, in: &transaction)
    }
  }
}
