import ShadowStore

/// What the finance screens read in one transaction: the settings and the live expenses.
public struct FinanceLedger: Sendable {
  public let settings: AccountSettingsRecord?
  public let expenses: [ExpenseRecord]
  /// Every cycle that wrote an expense, those deleted since included: deleting the expense does not make the cycle due again.
  public let confirmations: [CycleConfirmation]
  public let unreadable: Int

  private static let memoKey = ReadMemoKey("com.shadow.library.accruecore.finance-ledger")

  public static func load(from transaction: ReadTransaction) throws(FinanceError) -> FinanceLedger {
    try transaction.memoized(memoKey) { () throws(FinanceError) in try reading(transaction) }
  }

  public static func load<Source: RecordSource & ~Copyable>(from source: borrowing Source) throws(FinanceError) -> FinanceLedger {
    try reading(source)
  }

  private static func reading<Source: RecordSource & ~Copyable>(_ source: borrowing Source) throws(FinanceError) -> FinanceLedger {
    let expenses: AccrueListing<AccrueEntry<ExpenseRecord>>
    do throws(StoreError) {
      expenses = try ExpenseRecord.listing(in: source)
    } catch {
      throw FinanceError(error)
    }
    return FinanceLedger(
      settings: try settings(in: source), expenses: expenses.entries.filter { !$0.isRemoved }.map(\.record),
      confirmations: expenses.entries.compactMap { $0.record.cycle.map(CycleConfirmation.init) },
      unreadable: expenses.unreadable)
  }

  static func settings<Source: RecordSource & ~Copyable>(in source: borrowing Source) throws(FinanceError) -> AccountSettingsRecord? {
    let reading: AccrueReading<AccrueEntry<AccountSettingsRecord>>
    do throws(StoreError) {
      reading = try AccountSettingsRecord.read(key: .accountSettings, in: source)
    } catch {
      throw FinanceError(error)
    }
    switch reading {
    case .absent: return nil
    case .readable(let entry): return entry.record
    case .unreadable: throw .unreadable(AccrueKey.accountSettings.ref)
    }
  }
}
