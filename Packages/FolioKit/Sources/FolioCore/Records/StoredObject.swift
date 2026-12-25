import ShadowCore

/// Settings kept as one JSON object behind typed properties. Members this build does not know are kept, and one it cannot read counts as unset, so reading never
/// fails and an edit never loses what a newer build wrote.
public protocol StoredObject: StoredValue, Hashable {
  var members: [String: JSONValue] { get set }

  init()
}

extension StoredObject {
  public init?(stored: JSONValue) {
    guard let members = stored.objectValue else { return nil }
    self.init()
    self.members = members
  }

  public var stored: JSONValue { .object(members) }

  public var isEmpty: Bool { members.isEmpty }

  func value<Value: StoredValue>(_ name: String) -> Value? { members[name].flatMap(Value.init(stored:)) }

  /// Unsets the member for nil.
  mutating func set(_ name: String, _ value: (some StoredValue)?) { members[name] = value?.stored }

  func flag(_ name: String) -> Bool { members[name]?.boolValue ?? false }

  mutating func setFlag(_ name: String, _ flag: Bool) { members[name] = flag ? .bool(true) : nil }

  func choice<Value: RawRepresentable & CaseIterable & Hashable & Sendable>(_ name: String, _ fallback: Value) -> Value where Value.RawValue == String {
    members[name]?.stringValue.flatMap(Value.init(rawValue:)) ?? fallback
  }

  /// Whether a member says something that `value` cannot read.
  func isUnread<Value: StoredValue>(_ name: String, as type: Value.Type) -> Bool { members[name].map { !$0.isNull && Value(stored: $0) == nil } ?? false }

  /// Whether a member names something that `choice` reads as its fallback.
  func isUnread<Value: RawRepresentable & CaseIterable & Hashable & Sendable>(_ name: String, choosing type: Value.Type) -> Bool where Value.RawValue == String {
    members[name].map { !$0.isNull && $0.stringValue.flatMap(Value.init(rawValue:)) == nil } ?? false
  }

  mutating func setChoice<Value: RawRepresentable & CaseIterable & Hashable & Sendable>(_ name: String, _ value: Value, default fallback: Value) where Value.RawValue == String {
    members[name] = value == fallback ? nil : .string(value.rawValue)
  }
}
