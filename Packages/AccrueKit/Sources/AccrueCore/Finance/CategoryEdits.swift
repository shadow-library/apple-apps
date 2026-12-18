import Foundation
import ShadowStore

/// The only writer of the owner's choices on a category's record, in the caller's write. Each choice writes only its own field, so an archive and an
/// essential choice made apart on two devices both stay after the merge. Nil, writing nothing, when the choice is already recorded.
public enum CategoryEdits {
  /// Expenses fall back to these, so they always stay available.
  static let permanent: Set<String> = ["uncat", "subs"]

  /// Nil goes back to `CategoryEssentials`' default. A category without its record yet is written with `label` and the choice alone.
  @discardableResult
  public static func setEssential(_ key: CategoryKey, _ essential: Bool?, label: String, in transaction: inout WriteTransaction) throws(FinanceError)
    -> ExpenseCategoryRecord?
  {
    guard var record = try reading(key, in: transaction) else {
      guard essential != nil else { return nil }
      return try create(ExpenseCategoryRecord(key: key, label: label, essential: essential), omitting: .archived, in: &transaction)
    }
    guard record.essential != essential else { return nil }
    record.essential = essential
    try written { () throws(AccrueRecordError) in try ExpenseCategoryRecord.edit(AccrueKey.expenseCategory(key).ref, in: &transaction) { $0.essential = essential } }
    return record
  }

  @discardableResult
  public static func setArchived(_ key: CategoryKey, _ archived: Bool, label: String, in transaction: inout WriteTransaction) throws(FinanceError)
    -> ExpenseCategoryRecord?
  {
    guard !archived || !permanent.contains(key.key) else { throw .categoryPermanent(key) }
    guard var record = try reading(key, in: transaction) else {
      guard archived else { return nil }
      return try create(ExpenseCategoryRecord(key: key, label: label, archived: true), omitting: .essential, in: &transaction)
    }
    guard record.archived != archived else { return nil }
    record.archived = archived
    try written { () throws(AccrueRecordError) in try ExpenseCategoryRecord.edit(AccrueKey.expenseCategory(key).ref, in: &transaction) { $0.archived = archived } }
    return record
  }

  private static func create(_ record: ExpenseCategoryRecord, omitting field: ExpenseCategoryField, in transaction: inout WriteTransaction) throws(FinanceError)
    -> ExpenseCategoryRecord
  {
    try written { () throws(AccrueRecordError) in try record.createOmitting([field], in: &transaction) }
    return record
  }

  private static func reading(_ key: CategoryKey, in transaction: borrowing WriteTransaction) throws(FinanceError) -> ExpenseCategoryRecord? {
    let reading: AccrueReading<AccrueEntry<ExpenseCategoryRecord>>
    do throws(StoreError) {
      reading = try ExpenseCategoryRecord.read(key: .expenseCategory(key), in: transaction)
    } catch {
      throw FinanceError(error)
    }
    switch reading {
    case .readable(let entry): return entry.record
    case .absent: return nil
    case .unreadable: throw .unreadable(AccrueKey.expenseCategory(key).ref)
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
