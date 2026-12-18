import Foundation
import ShadowStore

public enum ExpenseHistoryAction: Sendable, Hashable {
  case created
  case cycleConfirmed(subscription: UUID)
  case updated(changes: [ExpenseFieldChange])
  /// A refund, with every field it moved: the amount, and the part paid from savings when it no longer fit.
  case refunded(from: Int64, to: Int64, changes: [ExpenseFieldChange])
}

public struct ExpenseHistoryEntry: Sendable, Hashable, Identifiable {
  /// The change's own id; the expense's for the entry that created it.
  public let id: UUID
  public let instantMillis: Int64
  public let action: ExpenseHistoryAction
}

/// An expense with what happened to it, newest first.
public struct ExpenseHistory: Sendable, Equatable {
  public let expense: AccrueReading<AccrueEntry<ExpenseRecord>>
  public let entries: [ExpenseHistoryEntry]
  /// Changes this version cannot read; one of them may be the expense's.
  public let unreadableChanges: Int

  static func read(_ id: UUID, in transaction: ReadTransaction) throws(StoreError) -> ExpenseHistory {
    let expense = try ExpenseRecord.read(id: id, in: transaction)
    guard let entry = expense.entry, !entry.isRemoved else { return ExpenseHistory(expense: expense, entries: [], unreadableChanges: 0) }
    let changes = try ExpenseChangeRecord.listing(in: transaction)
    var entries = changes.entries.map(\.record).filter { $0.expense == id }.map { change in
      ExpenseHistoryEntry(id: change.id, instantMillis: change.atMillis, action: action(of: change))
    }
    entries.sort { first, second in
      first.instantMillis != second.instantMillis ? first.instantMillis > second.instantMillis : first.id.uuidString > second.id.uuidString
    }
    let created = entry.record.cycle.map { ExpenseHistoryAction.cycleConfirmed(subscription: $0.subscription) } ?? .created
    entries.append(ExpenseHistoryEntry(id: id, instantMillis: entry.record.loggedAtMillis, action: created))
    return ExpenseHistory(expense: expense, entries: entries, unreadableChanges: changes.unreadable)
  }

  private static func action(of change: ExpenseChangeRecord) -> ExpenseHistoryAction {
    guard case .known(.refund)? = change.reason else { return .updated(changes: change.changes) }
    for case .amount(let from, let to) in change.changes { return .refunded(from: from, to: to, changes: change.changes) }
    return .updated(changes: change.changes)
  }
}
