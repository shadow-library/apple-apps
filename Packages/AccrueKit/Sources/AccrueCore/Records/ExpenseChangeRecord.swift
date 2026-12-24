import Foundation
import ShadowCore
import ShadowStore

public enum ExpenseFieldChange: Sendable, Hashable {
  case amount(from: Int64, to: Int64)
  case occurredOn(from: LocalDate, to: LocalDate)
  case category(from: CategoryKey, to: CategoryKey)
  case merchant(from: String?, to: String?)
  case note(from: String?, to: String?)
  case budget(from: UUID?, to: UUID?)
  case fromSavings(from: Int64?, to: Int64?)
  case goal(from: UUID?, to: UUID?)

  public static func changes(from before: ExpenseRecord, to after: ExpenseRecord) -> [ExpenseFieldChange] {
    var changes = [ExpenseFieldChange]()
    if before.amountMinor != after.amountMinor { changes.append(.amount(from: before.amountMinor, to: after.amountMinor)) }
    if before.occurredOn != after.occurredOn { changes.append(.occurredOn(from: before.occurredOn, to: after.occurredOn)) }
    if before.category != after.category { changes.append(.category(from: before.category, to: after.category)) }
    if text(before.note) != text(after.note) { changes.append(.note(from: text(before.note), to: text(after.note))) }
    if text(before.merchant) != text(after.merchant) { changes.append(.merchant(from: text(before.merchant), to: text(after.merchant))) }
    if before.budget != after.budget { changes.append(.budget(from: before.budget, to: after.budget)) }
    if before.fromSavingsMinor != after.fromSavingsMinor { changes.append(.fromSavings(from: before.fromSavingsMinor, to: after.fromSavingsMinor)) }
    if before.goal != after.goal { changes.append(.goal(from: before.goal, to: after.goal)) }
    return changes
  }

  private static func text(_ value: String?) -> String? {
    guard let value, !value.isEmpty else { return nil }
    return value
  }
}

extension ExpenseFieldChange: StoredValue {
  private enum Field: String {
    case amount = "amount_minor"
    case occurredOn = "occurred_on"
    case category
    case merchant
    case note
    case budget
    case fromSavings = "from_savings_minor"
    case goal
  }

  public init?(stored: JSONValue) {
    guard
      let change = MemberReader<ExpenseFieldChangeMember>.nested(
        stored,
        { reader throws(AccrueUnreadable) -> ExpenseFieldChange in
          let name: String = try reader.required(.field)
          switch Field(rawValue: name) {
          case .amount: return .amount(from: try reader.required(.from), to: try reader.required(.to))
          case .occurredOn: return .occurredOn(from: try reader.required(.from), to: try reader.required(.to))
          case .category: return .category(from: try reader.required(.from), to: try reader.required(.to))
          case .merchant: return .merchant(from: try reader.optional(.from), to: try reader.optional(.to))
          case .note: return .note(from: try reader.optional(.from), to: try reader.optional(.to))
          case .budget: return .budget(from: try reader.optional(.from), to: try reader.optional(.to))
          case .fromSavings: return .fromSavings(from: try reader.optional(.from), to: try reader.optional(.to))
          case .goal: return .goal(from: try reader.optional(.from), to: try reader.optional(.to))
          case nil: throw .invalid(field: ExpenseFieldChangeMember.field.rawValue)
          }
        })
    else { return nil }
    self = change
  }

  public var stored: JSONValue {
    var members = RecordMembers<ExpenseFieldChangeMember>()
    switch self {
    case .amount(let from, let to): Self.put(&members, .amount, from, to)
    case .occurredOn(let from, let to): Self.put(&members, .occurredOn, from, to)
    case .category(let from, let to): Self.put(&members, .category, from, to)
    case .merchant(let from, let to): Self.put(&members, .merchant, from, to)
    case .note(let from, let to): Self.put(&members, .note, from, to)
    case .budget(let from, let to): Self.put(&members, .budget, from, to)
    case .fromSavings(let from, let to): Self.put(&members, .fromSavings, from, to)
    case .goal(let from, let to): Self.put(&members, .goal, from, to)
    }
    return members.json
  }

  private static func put<Value: StoredValue>(_ members: inout RecordMembers<ExpenseFieldChangeMember>, _ field: Field, _ from: Value?, _ to: Value?) {
    members.put(.field, field.rawValue)
    members.put(.from, from)
    members.put(.to, to)
  }
}

/// What one edit changed. Appended, so two devices editing one expense at once both keep their change in the history, whichever edit the expense's
/// registers kept. `reason` names why an edit was made when it was more than a correction.
public struct ExpenseChangeRecord: AppendedAccrueRecord {
  public static let kind = AccrueKind.expenseChange

  public let id: UUID
  public let expense: UUID
  public let atMillis: Int64
  public let changes: [ExpenseFieldChange]
  public let reason: StoredChoice<ExpenseChangeReason>?

  public init(id: UUID, expense: UUID, atMillis: Int64, changes: [ExpenseFieldChange], reason: StoredChoice<ExpenseChangeReason>? = nil) {
    self.id = id
    self.expense = expense
    self.atMillis = atMillis
    self.changes = changes
    self.reason = reason
  }

  public init(id: UUID, reading reader: MemberReader<ExpenseChangeMember>) throws(AccrueUnreadable) {
    self.init(
      id: id, expense: try reader.required(.expense), atMillis: try reader.required(.atMillis), changes: try reader.required(.changes), reason: try reader.optional(.reason))
  }

  public var members: RecordMembers<ExpenseChangeMember> {
    var members = RecordMembers<ExpenseChangeMember>()
    members.put(.expense, expense)
    members.put(.atMillis, atMillis)
    members.put(.changes, changes)
    members.put(.reason, reason)
    return members
  }
}

public enum ExpenseChangeReason: String, CaseIterable, Hashable, Sendable {
  case refund
}

/// A purged change as it was stored, one this version cannot read included.
struct StoredExpenseChange: Sendable, Equatable {
  private static let domain = "com.shadow.library.accruecore.restored-expense-change"

  let ref: EntityRef
  let item: [String: JSONValue]
  let clock: HLCTimestamp

  func restore(in transaction: inout WriteTransaction) throws(AccrueRecordError) {
    do throws(StoreError) {
      _ = try transaction.append(ExpenseChangeRecord.ref(derivedID(Self.domain, ref.key.rawValue)), item: item)
    } catch {
      throw .store(error)
    }
  }
}

extension ExpenseChangeRecord {
  private static func stored(of expense: UUID, in transaction: borrowing WriteTransaction) throws(AccrueRecordError) -> [StoredExpenseChange] {
    do throws(StoreError) {
      var changes = [StoredExpenseChange]()
      for (ref, state) in try transaction.states(ofKind: kind.entityKind, scope: .vault) {
        guard case .appended(let stored) = state, let member = stored.item[ExpenseChangeMember.expense.rawValue], UUID(stored: member) == expense else { continue }
        changes.append(StoredExpenseChange(ref: ref, item: stored.item, clock: stored.clock))
      }
      return changes.sorted { $0.clock != $1.clock ? $0.clock < $1.clock : $0.ref < $1.ref }
    } catch {
      throw .store(error)
    }
  }

  static func changes(of expense: UUID, in transaction: borrowing WriteTransaction) throws(AccrueRecordError) -> [ExpenseChangeRecord] {
    try stored(of: expense, in: transaction).compactMap { change in
      guard let id = UUID(uuidString: change.ref.key.rawValue), let reader = MemberReader<ExpenseChangeMember>(object: .object(change.item)) else { return nil }
      return try? ExpenseChangeRecord(id: id, reading: reader)
    }
  }

  @discardableResult
  static func purge(expense: UUID, in transaction: inout WriteTransaction) throws(AccrueRecordError) -> [StoredExpenseChange] {
    let changes = try stored(of: expense, in: transaction)
    do throws(StoreError) {
      for change in changes { _ = try transaction.purge(change.ref) }
    } catch {
      throw .store(error)
    }
    return changes
  }
}
