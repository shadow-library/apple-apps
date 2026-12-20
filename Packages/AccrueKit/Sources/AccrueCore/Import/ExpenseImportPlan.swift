import Foundation
import ShadowCore
import ShadowStore

public enum ExpenseImportStatus: Sendable, Hashable {
  case new
  /// An expense with the same date, amount and currency is already here, however it was logged; one there answers for one in the file.
  case possibleDuplicate
  case alreadyImported
  /// Imported before and deleted since.
  case deletedBefore
}

/// One expense of the file against what the vault holds.
public struct ExpenseImportItem: Sendable, Hashable, Identifiable {
  public let row: ExpenseImportRow
  public let status: ExpenseImportStatus
  public let category: CategoryKey
  /// The file names a category that is not one of the owner's.
  public let hasUnknownCategory: Bool
  /// No live budget counts its currency on its date.
  public let needsBudget: Bool
  /// It falls in a period of its budget that has closed, whose spending and savings stay as they were judged.
  public let isInClosedPeriod: Bool

  public var id: UUID { row.id }
}

/// What the owner decides before importing.
public struct ExpenseImportChoices: Sendable, Hashable {
  public var includesPossibleDuplicates: Bool
  public var includesDeleted: Bool
  /// The currencies to start a monthly budget in, without a limit, for the expenses no budget counts; the others' expenses are left out.
  public var newBudgets: Set<CurrencyCode>

  public init(includesPossibleDuplicates: Bool = false, includesDeleted: Bool = false, newBudgets: Set<CurrencyCode> = []) {
    self.includesPossibleDuplicates = includesPossibleDuplicates
    self.includesDeleted = includesDeleted
    self.newBudgets = newBudgets
  }
}

/// The file's expenses as they would be imported now. The write reads it again in its own transaction, so nothing changed since is written twice.
public struct ExpenseImportPlan: Sendable, Hashable {
  /// In the file's order.
  public let items: [ExpenseImportItem]
  public let problems: [ExpenseImportProblem]
  /// The currencies with an expense no budget counts, in the order the file first needs them.
  public let currenciesNeedingBudget: [CurrencyCode]

  /// Every missing budget is started, possible duplicates stay out, and deleted expenses come back only when the file brings nothing else, as after an
  /// import was undone.
  public var suggestedChoices: ExpenseImportChoices {
    let importable = items.filter { $0.status == .new }
    return ExpenseImportChoices(includesDeleted: importable.isEmpty && count(.possibleDuplicate) == 0, newBudgets: Set(currenciesNeedingBudget))
  }

  public func count(_ status: ExpenseImportStatus) -> Int {
    items.count { $0.status == status }
  }

  /// What `choices` import, in the file's order.
  public func selected(_ choices: ExpenseImportChoices) -> [ExpenseImportItem] {
    items.filter { item in
      guard !item.needsBudget || choices.newBudgets.contains(item.row.currency) else { return false }
      switch item.status {
      case .new: return true
      case .possibleDuplicate: return choices.includesPossibleDuplicates
      case .alreadyImported: return false
      case .deletedBefore: return choices.includesDeleted
      }
    }
  }

  static func make<Source: RecordSource & ~Copyable>(_ file: ExpenseImportFile, in source: borrowing Source) throws(FinanceError) -> ExpenseImportPlan {
    let budgets = try Budgets.live(in: source)
    let expenses: [AccrueEntry<ExpenseRecord>]
    let categories: [ExpenseCategoryRecord]
    let closed: Set<PeriodCloseKey>
    do throws(StoreError) {
      expenses = try ExpenseRecord.listing(in: source).entries
      categories = try ExpenseCategoryRecord.listing(in: source).entries.map(\.record)
      closed = Set(try PeriodCloseRecord.listing(in: source).entries.map(\.record.closeKey))
    } catch {
      throw FinanceError(error)
    }

    let removed = Dictionary(expenses.map { ($0.record.id, $0.isRemoved) }) { first, _ in first }
    let rowIDs = Set(file.rows.map(\.id))
    var unmatched = Dictionary(expenses.filter { !$0.isRemoved && !rowIDs.contains($0.record.id) }.map { (Likeness($0.record), 1) }, uniquingKeysWith: +)
    let names = CategoryNames(categories)
    var needing = [CurrencyCode]()
    let items = file.rows.map { row in
      let category = row.category.map(names.key(named:))
      let assigned = BudgetAssignment.assign(currency: row.currency, occurredOn: row.date, spending: .expense, override: nil, among: budgets)
      let period = assigned.flatMap { assigned in
        budgets.budget(assigned.budget)?.period(containing: row.date).map { PeriodCloseKey(budget: assigned.budget, periodStart: $0.start) }
      }
      if assigned == nil, removed[row.id] != false, !needing.contains(row.currency) { needing.append(row.currency) }
      return ExpenseImportItem(
        row: row, status: status(of: row, removed: removed[row.id], unmatched: &unmatched), category: (category ?? nil) ?? names.uncategorised,
        hasUnknownCategory: category == .some(nil), needsBudget: assigned == nil, isInClosedPeriod: period.map(closed.contains) ?? false)
    }
    return ExpenseImportPlan(items: items, problems: file.problems, currenciesNeedingBudget: needing)
  }

  private static func status(of row: ExpenseImportRow, removed: Bool?, unmatched: inout [Likeness: Int]) -> ExpenseImportStatus {
    if let removed { return removed ? .deletedBefore : .alreadyImported }
    let likeness = Likeness(row)
    guard let left = unmatched[likeness], left > 0 else { return .new }
    unmatched[likeness] = left - 1
    return .possibleDuplicate
  }

  private struct Likeness: Hashable {
    let date: LocalDate
    let amountMinor: Int64
    let currency: CurrencyCode

    init(_ expense: ExpenseRecord) {
      date = expense.occurredOn
      amountMinor = expense.amountMinor
      currency = expense.currency
    }

    init(_ row: ExpenseImportRow) {
      date = row.date
      amountMinor = row.amountMinor
      currency = row.currency
    }
  }
}

/// The owner's categories by key and by label, whatever the case.
private struct CategoryNames {
  let uncategorised: CategoryKey
  private let keys: [String: CategoryKey]

  init(_ records: [ExpenseCategoryRecord]) {
    guard let uncategorised = MoneyBook.uncategorised else { preconditionFailure("the uncategorised key is a category key") }
    self.uncategorised = uncategorised
    let byKey = (MoneyBook.builtInCategories + records.map(\.categoryKey)).map { ($0.key, $0) }
    let byLabel = records.map { (Self.folded($0.label), $0.categoryKey) }
    keys = Dictionary(byKey + byLabel) { first, _ in first }
  }

  func key(named name: String) -> CategoryKey? {
    keys[Self.folded(name)]
  }

  private static func folded(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}
