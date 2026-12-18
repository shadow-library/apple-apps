import Foundation
import ShadowCore
import ShadowStore

public enum BudgetCloseWrite: Sendable, Equatable {
  case closed(PeriodClose)
  case alreadyClosed
  /// The period no longer closes as the write reads the vault (a limit removed, the budget deleted, an expense waiting for a rate again).
  case notClosable
}

/// The only writer of period closes. The write judges the period again as it reads the vault, at the moment it was first judged, so what it freezes is
/// what the vault holds when it commits. Two devices closing the same period both write one key: the earlier write stays on both.
public enum BudgetCloses {
  public static func close(_ period: ClosablePeriod, in transaction: inout WriteTransaction) throws(FinanceError) -> BudgetCloseWrite {
    let book = try BudgetBook.reading(transaction)
    guard book.closes[period.key] == nil else { return .alreadyClosed }
    guard let fresh = BudgetCloseReads.closable(book, at: period.judged).first(where: { $0.key == period.key }) else { return .notClosable }
    let close = fresh.close
    do throws(AccrueRecordError) {
      try PeriodCloseRecord(budget: fresh.budget.id, periodStart: fresh.period.start, close: close).create(in: &transaction)
    } catch {
      throw FinanceError(error)
    }
    return .closed(close)
  }
}

extension WriteTransaction {
  /// What has been written so far, as the read models read it.
  borrowing func reads<Value>(_ body: (ReadTransaction) throws(AccrueReadError) -> Value) throws(FinanceError) -> Value {
    do throws(AccrueReadError) {
      return try body(ReadTransaction(database: database, registry: AccrueSchema.registry))
    } catch {
      switch error {
      case .finance(let finance): throw finance
      case .store(let store): throw FinanceError(store)
      case .invalidPage: throw .store(error.code)
      }
    }
  }
}

extension BudgetBook {
  static func reading(_ transaction: borrowing WriteTransaction) throws(FinanceError) -> BudgetBook {
    try transaction.reads { source throws(AccrueReadError) in try load(from: source) }
  }
}
