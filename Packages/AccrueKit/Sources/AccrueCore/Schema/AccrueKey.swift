import Foundation
import ShadowCore
import ShadowStore

/// Natural keys: two devices that create the same thing create one entity. The hashed components and their order are frozen.
public enum AccrueKey: Hashable, Sendable {
  case expenseCategory(CategoryKey)
  case fxRate(base: CurrencyCode, quote: CurrencyCode, date: LocalDate)
  case accountSettings
  case insightSchedule
  case periodClose(budget: UUID, periodStart: LocalDate)

  public static let scope = "com.shadow.library.accruecore"

  public var kind: AccrueKind {
    switch self {
    case .expenseCategory: .expenseCategory
    case .fxRate: .fxRate
    case .accountSettings: .accountSettings
    case .insightSchedule: .insightSchedule
    case .periodClose: .periodClose
    }
  }

  public var ref: EntityRef {
    EntityRef(kind: kind.entityKind, key: EntityKey.natural(scope: Self.scope, kind: kind.entityKind, components: members.map(\.text)))
  }

  public var stored: JSONValue {
    .object(Dictionary(uniqueKeysWithValues: members.map { ($0.name, JSONValue.string($0.text)) }))
  }

  public init(stored: JSONValue, of ref: EntityRef) throws(AccrueUnreadable) {
    guard let kind = AccrueKind(ref.kind), let members = stored.objectValue else { throw .invalid(field: CommonField.naturalKey.rawValue) }
    let reader = KeyReader(members: members)
    switch kind {
    case .expenseCategory:
      self = .expenseCategory(try reader.value("key", ["key"]))
    case .fxRate:
      let names = ["base", "quote", "date"]
      self = .fxRate(base: try reader.value("base", names), quote: try reader.value("quote", names), date: try reader.value("date", names))
    case .accountSettings:
      guard members.isEmpty else { throw .invalid(field: CommonField.naturalKey.rawValue) }
      self = .accountSettings
    case .insightSchedule:
      guard members.isEmpty else { throw .invalid(field: CommonField.naturalKey.rawValue) }
      self = .insightSchedule
    case .periodClose:
      let names = ["budget", "period_start"]
      self = .periodClose(budget: try reader.value("budget", names), periodStart: try reader.value("period_start", names))
    case .expense, .expenseChange, .expensePreset, .receipt, .subscription, .budget, .savingsGoal, .insight:
      throw .identity(ref)
    }
    guard self.ref == ref else { throw .keyMismatch(ref) }
  }

  private var members: [(name: String, text: String)] {
    switch self {
    case .expenseCategory(let key): [("key", key.key)]
    case .fxRate(let base, let quote, let date): [("base", base.code), ("quote", quote.code), ("date", date.isoString)]
    case .accountSettings, .insightSchedule: []
    case .periodClose(let budget, let periodStart): [("budget", budget.lowercasedString), ("period_start", periodStart.isoString)]
    }
  }
}

private struct KeyReader {
  let members: [String: JSONValue]

  func value<Value: StoredValue>(_ name: String, _ expected: [String]) throws(AccrueUnreadable) -> Value {
    guard members.count == expected.count, members.keys.allSatisfy({ key in expected.contains { $0.utf8.elementsEqual(key.utf8) } }) else {
      throw .invalid(field: CommonField.naturalKey.rawValue)
    }
    guard let json = members[name], let value = Value(stored: json) else { throw .invalid(field: CommonField.naturalKey.rawValue) }
    return value
  }
}
