import Foundation
import ShadowStore

/// How many of a preset one log holds: a whole number in `range`.
public struct ExpensePresetQuantity: Hashable, Sendable {
  public static let range: ClosedRange<Int> = 1...99
  public static let one = ExpensePresetQuantity(checked: 1)

  public let value: Int

  public init(_ value: Int) throws(FinanceError) {
    guard Self.range.contains(value) else { throw .quantityOutOfRange(value) }
    self.value = value
  }

  private init(checked value: Int) {
    self.value = value
  }
}

/// Logs an expense from a preset: the unit price times the quantity, with the preset's currency, category and merchant, dated by the device's day. It
/// names no budget, goal or draw on savings, so `BudgetAssignment` decides where it counts, and it keeps no link to the preset.
public enum ExpensePresetLog {
  /// The expense `log` writes. The note is the caller's words for it (Core has no user-facing strings); blank is no note.
  public static func expense(
    from preset: ExpensePresetRecord, quantity: ExpensePresetQuantity, id: UUID, on day: LocalDate, loggedAtMillis: Int64, zone: String, note: String?
  ) throws(FinanceError) -> ExpenseRecord {
    let (product, overflow) = preset.unitMinor.multipliedReportingOverflow(by: Int64(quantity.value))
    let total = overflow ? Int64.max : product
    try AmountLimits.check(total, currency: preset.currency, requiresPositive: true)
    let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
    return ExpenseRecord(
      id: id, amountMinor: total, currency: preset.currency, occurredOn: day, category: preset.category, merchant: preset.merchant,
      note: trimmed?.isEmpty == false ? trimmed : nil, loggedAtMillis: loggedAtMillis, loggedZone: zone)
  }

  /// Reads the live preset inside this write, so an edit that reached the store first is the one logged, and creates its expense through
  /// `ExpenseEdits.create` as a manual one. `note` words the note from the preset as read.
  @discardableResult
  public static func log(
    _ preset: UUID, quantity: ExpensePresetQuantity, id: UUID, on day: LocalDate, loggedAtMillis: Int64, zone: String, note: (ExpensePresetRecord) -> String?,
    issuer: CommandIssuer, in transaction: inout WriteTransaction
  ) throws(CommandIssueError) -> (command: MemoirCommand, expense: ExpenseRecord) {
    let expense: ExpenseRecord
    do throws(FinanceError) {
      let current = try ExpensePresetEdits.present(preset, in: transaction)
      expense = try self.expense(from: current, quantity: quantity, id: id, on: day, loggedAtMillis: loggedAtMillis, zone: zone, note: note(current))
    } catch {
      throw .refused(.finance(error))
    }
    return try ExpenseEdits.create(expense, source: .manual, issuer: issuer, in: &transaction)
  }
}
