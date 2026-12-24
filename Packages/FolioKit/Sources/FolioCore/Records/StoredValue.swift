import Foundation
import ShadowCore
import ShadowSync

public protocol StoredValue: Sendable, Equatable {
  init?(stored: JSONValue)
  var stored: JSONValue { get }
}

extension String: StoredValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self = text
  }

  public var stored: JSONValue { .string(self) }
}

extension Int: StoredValue {
  public init?(stored: JSONValue) {
    guard let number = stored.intValue, let value = Int(exactly: number) else { return nil }
    self = value
  }

  public var stored: JSONValue { .int(Int64(self)) }
}

extension Int64: StoredValue {
  public init?(stored: JSONValue) {
    guard let number = stored.intValue else { return nil }
    self = number
  }

  public var stored: JSONValue { .int(self) }
}

extension Bool: StoredValue {
  public init?(stored: JSONValue) {
    guard let flag = stored.boolValue else { return nil }
    self = flag
  }

  public var stored: JSONValue { .bool(self) }
}

extension StoredValue where Self: RawRepresentable, RawValue == String {
  public init?(stored: JSONValue) {
    guard let name = stored.stringValue else { return nil }
    self.init(rawValue: name)
  }

  public var stored: JSONValue { .string(rawValue) }
}

extension UUID: StoredValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue, let id = UUID(uuidString: text), id.lowercasedString.utf8.elementsEqual(text.utf8) else { return nil }
    self = id
  }

  public var stored: JSONValue { .string(lowercasedString) }
}

extension BlobID: StoredValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(description) }
}

extension JSONValue: StoredValue {
  public init?(stored: JSONValue) {
    self = stored
  }

  public var stored: JSONValue { self }
}

extension Array: StoredValue where Element: StoredValue {
  /// Reads every element or nothing, so that an edit never drops what this build cannot read.
  public init?(stored: JSONValue) {
    guard let elements = stored.arrayValue else { return nil }
    let values = elements.compactMap(Element.init(stored:))
    guard values.count == elements.count else { return nil }
    self = values
  }

  public var stored: JSONValue { .array(map(\.stored)) }
}

/// A stored name this build may not know. An unknown one is shown as unsupported and written back unchanged.
public enum StoredChoice<Value: RawRepresentable & CaseIterable & Hashable & Sendable>: Hashable, Sendable, StoredValue where Value.RawValue == String {
  case known(Value)
  case unknown(String)

  public init(rawValue: String) {
    guard let match = Value.allCases.first(where: { $0.rawValue.utf8.elementsEqual(rawValue.utf8) }) else {
      self = .unknown(rawValue)
      return
    }
    self = .known(match)
  }

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(rawValue: text)
  }

  public var rawValue: String {
    switch self {
    case .known(let value): value.rawValue
    case .unknown(let text): text
    }
  }

  public var known: Value? {
    guard case .known(let value) = self else { return nil }
    return value
  }

  public var stored: JSONValue { .string(rawValue) }

  public static func == (lhs: StoredChoice, rhs: Value) -> Bool { lhs.known == rhs }
  public static func != (lhs: StoredChoice, rhs: Value) -> Bool { lhs.known != rhs }
}
