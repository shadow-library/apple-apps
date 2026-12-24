import Foundation
import ShadowCore
import ShadowStore

/// The only writer of a category's record, in the caller's write. Each choice writes only its own field, so an archive and an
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

  /// A category of the owner's own. Its key comes from its name, so two devices adding the same name add one category; one archived under that name returns.
  @discardableResult
  public static func add(named name: String, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseCategoryRecord {
    let label = try checkedLabel(name, for: nil, in: transaction)
    let key = try freeKey(for: label, in: transaction)
    let record = ExpenseCategoryRecord(key: key, label: label)
    guard let existing = try reading(key, in: transaction) else {
      try written { () throws(AccrueRecordError) in try record.createOmitting([.essential], in: &transaction) }
      return record
    }
    try setArchived(key, false, label: label, in: &transaction)
    var returned = existing
    returned.archived = false
    return returned
  }

  /// Nil, writing nothing, when it already has the name. A built-in category goes by the app's own word for it, so only the owner's own are renamed.
  @discardableResult
  public static func rename(_ key: CategoryKey, to name: String, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpenseCategoryRecord? {
    guard !MoneyBook.builtInCategories.contains(key) else { throw .categoryPermanent(key) }
    let label = try checkedLabel(name, for: key, in: transaction)
    guard var record = try reading(key, in: transaction) else {
      return try create(ExpenseCategoryRecord(key: key, label: label), omitting: .essential, in: &transaction)
    }
    guard record.label != label else { return nil }
    record.label = label
    try written { () throws(AccrueRecordError) in try ExpenseCategoryRecord.edit(AccrueKey.expenseCategory(key).ref, in: &transaction) { $0.label = label } }
    return record
  }

  private static func checkedLabel(_ name: String, for key: CategoryKey?, in transaction: borrowing WriteTransaction) throws(FinanceError) -> String {
    let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !label.isEmpty else { throw .categoryNameRequired }
    let records: [ExpenseCategoryRecord]
    do throws(StoreError) {
      records = try ExpenseCategoryRecord.listing(in: transaction).entries.map(\.record)
    } catch {
      throw FinanceError(error)
    }
    let taken = records.filter { !$0.archived }.map { ($0.categoryKey, $0.label) } + MoneyBook.builtInCategories.map { ($0, $0.key) }
    if let same = taken.first(where: { $0.0 != key && folded($0.1) == folded(label) }) { throw .categoryExists(same.0) }
    return label
  }

  /// A key free, or held only by an archived category of the same name.
  private static func freeKey(for label: String, in transaction: borrowing WriteTransaction) throws(FinanceError) -> CategoryKey {
    let letters = folded(label).map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }
    let words = String(letters).split(separator: "_").joined(separator: "_").prefix(CategoryKey.maximumLength - 4)
    let hash = derivedID("com.shadow.library.accruecore.category-key", folded(label)).lowercasedString.prefix(8)
    let stem = words.isEmpty ? "own_\(hash)" : String(words)
    for number in 1... {
      guard let key = CategoryKey(number == 1 ? stem : "\(stem)_\(number)") else { break }
      guard !MoneyBook.builtInCategories.contains(key) else { continue }
      guard let existing = try reading(key, in: transaction) else { return key }
      if folded(existing.label) == folded(label) { return key }
    }
    throw .categoryNameRequired
  }

  private static func folded(_ name: String) -> String {
    name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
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
