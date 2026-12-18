import Foundation
import ShadowCore
import ShadowStore

public enum ExpensePresetTap: String, CaseIterable, Hashable, Sendable {
  case logNow = "log_now"
  case asksQuantity = "asks_quantity"
}

/// An expense the owner logs often, at a unit price; an expense logged from it keeps no link to it, so editing the preset never changes one already logged.
public struct ExpensePresetRecord: IdentifiedRecord, RemovableAccrueRecord, Hashable {
  public static let kind = AccrueKind.expensePreset

  public let id: UUID
  public var name: String
  public var unitMinor: Int64
  public var currency: CurrencyCode
  public var category: CategoryKey
  public var merchant: String?
  public var tap: StoredChoice<ExpensePresetTap>
  public var rank: ListRank

  public init(
    id: UUID, name: String, unitMinor: Int64, currency: CurrencyCode, category: CategoryKey, merchant: String? = nil, tap: StoredChoice<ExpensePresetTap> = .known(.logNow),
    rank: ListRank
  ) {
    self.id = id
    self.name = name
    self.unitMinor = unitMinor
    self.currency = currency
    self.category = category
    self.merchant = merchant
    self.tap = tap
    self.rank = rank
  }

  public init(id: UUID, reading reader: MemberReader<ExpensePresetField>) throws(AccrueUnreadable) {
    self.init(
      id: id, name: try reader.required(.name), unitMinor: try reader.required(.unitMinor), currency: try reader.required(.currency),
      category: try reader.required(.category), merchant: try reader.optional(.merchant), tap: try reader.required(.tap), rank: try reader.required(.rank))
  }

  public var members: RecordMembers<ExpensePresetField> {
    var members = RecordMembers<ExpensePresetField>()
    members.put(.name, name)
    members.put(.unitMinor, unitMinor)
    members.put(.currency, currency)
    members.put(.category, category)
    members.put(.merchant, merchant)
    members.put(.tap, tap)
    members.put(.rank, rank)
    return members
  }

  public func validate() throws(FinanceError) {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .presetNameRequired }
    try AmountLimits.check(unitMinor, currency: currency, requiresPositive: true)
  }
}
