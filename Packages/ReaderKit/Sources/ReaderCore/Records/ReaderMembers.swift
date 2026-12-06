import ShadowCore
import ShadowStore

public struct ReaderMembers<Field: ReaderField>: Sendable, Equatable {
  public private(set) var values: [String: JSONValue] = [:]

  public init() {}

  public mutating func put(_ field: Field, _ value: (some ReaderValue)?) {
    values[field.rawValue] = value?.stored
  }

  public var json: JSONValue { .object(values) }
}

public struct ReaderMemberReader<Field: ReaderField>: Sendable {
  private let values: [ExactString: JSONValue]

  init(_ values: [ExactString: JSONValue]) {
    self.values = values
  }

  init?(object json: JSONValue) {
    guard let members = json.objectValue else { return nil }
    self.init(Dictionary(members.map { (ExactString($0.key), $0.value) }) { first, _ in first })
  }

  public func required<Value: ReaderValue>(_ field: Field) throws(ReaderUnreadable) -> Value {
    guard let json = values[ExactString(field.rawValue)] else { throw .missing(field: field.rawValue) }
    guard let value = Value(stored: json) else { throw .invalid(field: field.rawValue) }
    return value
  }

  public func optional<Value: ReaderValue>(_ field: Field) throws(ReaderUnreadable) -> Value? {
    guard let json = values[ExactString(field.rawValue)], !json.isNull else { return nil }
    guard let value = Value(stored: json) else { throw .invalid(field: field.rawValue) }
    return value
  }

  public func optional(_ field: Field, within range: ClosedRange<Int>) throws(ReaderUnreadable) -> Int? {
    guard let value: Int = try optional(field) else { return nil }
    guard range.contains(value) else { throw .invalid(field: field.rawValue) }
    return value
  }

  public func required(_ field: Field, within range: ClosedRange<Int>) throws(ReaderUnreadable) -> Int {
    let value: Int = try required(field)
    guard range.contains(value) else { throw .invalid(field: field.rawValue) }
    return value
  }

  func common(_ field: CommonField) -> JSONValue? {
    values[ExactString(field.rawValue)]
  }

  func requireOnlyDeclaredMembers() throws(ReaderUnreadable) {
    let known = Set(Field.allCases.map { ExactString($0.rawValue) })
    if let stray = values.keys.sorted().first(where: { !known.contains($0) }) { throw .unexpected(field: stray.value) }
  }

  static func nested<Value>(_ json: JSONValue, _ read: (ReaderMemberReader<Field>) throws(ReaderUnreadable) -> Value) -> Value? {
    guard let reader = ReaderMemberReader(object: json) else { return nil }
    do throws(ReaderUnreadable) {
      try reader.requireOnlyDeclaredMembers()
      return try read(reader)
    } catch {
      return nil
    }
  }
}

enum Counts {
  static let natural = 0...Int.max
  static let positive = 1...Int.max
}
