import Foundation

enum FixtureError: Error, CustomStringConvertible {
  case malformed(String)

  var description: String {
    switch self {
    case .malformed(let detail): "Malformed fixture value: \(detail)"
    }
  }
}

/// A JSON value from a reference fixture, or a native output built for comparison with one.
indirect enum FixtureValue: Decodable, Equatable, CustomStringConvertible {
  case null
  case bool(Bool)
  case int(Int)
  case double(Double)
  case string(String)
  case array([FixtureValue])
  case object([String: FixtureValue])

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let flag = try? container.decode(Bool.self) {
      self = .bool(flag)
    } else if let number = try? container.decode(Int.self) {
      self = .int(number)
    } else if let number = try? container.decode(Double.self) {
      self = .double(number)
    } else if let text = try? container.decode(String.self) {
      self = .string(text)
    } else if let items = try? container.decode([FixtureValue].self) {
      self = .array(items)
    } else {
      self = .object(try container.decode([String: FixtureValue].self))
    }
  }

  var description: String {
    switch self {
    case .null: "null"
    case .bool(let flag): "\(flag)"
    case .int(let number): "\(number)"
    case .double(let number): "\(number)"
    case .string(let text): "\"\(text)\""
    case .array(let items): "[\(items.map(\.description).joined(separator: ","))]"
    case .object(let members): "{\(members.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ","))}"
    }
  }

  subscript(key: String) -> FixtureValue {
    get throws {
      guard case .object(let members) = self, let value = members[key] else { throw FixtureError.malformed("no \(key) in \(self)") }
      return value
    }
  }

  var int: Int {
    get throws {
      guard case .int(let number) = self else { throw FixtureError.malformed("\(self) is not an integer") }
      return number
    }
  }

  var optionalInt: Int? {
    get throws {
      if case .null = self { return nil }
      return try int
    }
  }

  var bool: Bool {
    get throws {
      guard case .bool(let flag) = self else { throw FixtureError.malformed("\(self) is not a boolean") }
      return flag
    }
  }

  var string: String {
    get throws {
      guard case .string(let text) = self else { throw FixtureError.malformed("\(self) is not a string") }
      return text
    }
  }

  var array: [FixtureValue] {
    get throws {
      guard case .array(let items) = self else { throw FixtureError.malformed("\(self) is not an array") }
      return items
    }
  }
}

struct VectorCase: Decodable {
  let id: String
  let input: FixtureValue
  let output: FixtureValue
}
