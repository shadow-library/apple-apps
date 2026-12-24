import ShadowCore

/// A value stored as one object that a newer build may add to. What this build does not know in it, or cannot read, never keeps the rest from being read, and is
/// written back as it came.
protocol OpenObject: StoredValue, Hashable {
  /// Nil when a member is missing that the value cannot be without.
  init?(members: [String: JSONValue])

  /// What this build writes.
  var members: [String: JSONValue] { get }
  var rest: StoredRest { get set }
}

extension OpenObject {
  public init?(stored: JSONValue) {
    guard let members = stored.objectValue else { return nil }
    self.init(members: members)
    rest = StoredRest(of: members, readAs: self.members)
  }

  public var stored: JSONValue { .object(rest.completing(members)) }

  /// What a member says where this build reads something else.
  func unread(_ name: String) -> JSONValue? { rest.settled(under: members)[name] }

  /// Lets go of what was left of a member, for an owner who chooses the very thing this build reads in its place.
  mutating func settle(_ name: String) { rest = rest.without(name) }

  /// Equal when they are written alike: what was left of a member that has been set since tells nothing.
  public static func == (first: Self, second: Self) -> Bool { first.stored == second.stored }

  public func hash(into hasher: inout Hasher) { hasher.combine(stored) }
}

/// What an object says beyond what this build reads from it. Each member of it holds for as long as what was read in its place is unchanged, so an edit of one
/// part loses nothing a newer build wrote in another, and one of that very part wins. A member that is null counts as not there.
struct StoredRest: Hashable, Sendable {
  private struct Member: Hashable, Sendable {
    let stored: JSONValue
    /// What this build writes in its place.
    let read: JSONValue?
  }

  private var members: [String: Member] = [:]

  init() {}

  init(of stored: [String: JSONValue], readAs read: [String: JSONValue]) {
    for (name, value) in stored where !value.isNull && value != read[name] { members[name] = Member(stored: value, read: read[name]) }
  }

  var isEmpty: Bool { members.isEmpty }

  subscript(name: String) -> JSONValue? { members[name]?.stored }

  func completing(_ written: [String: JSONValue]) -> [String: JSONValue] {
    guard !isEmpty else { return written }
    return members.reduce(into: written) { result, member in if written[member.key] == member.value.read { result[member.key] = member.value.stored } }
  }

  /// Without the members that have been set since.
  func settled(under written: [String: JSONValue]) -> StoredRest {
    var settled = self
    for (name, member) in members where written[name] != member.read { settled.members[name] = nil }
    return settled
  }

  func without(_ names: String...) -> StoredRest {
    var rest = self
    for name in names { rest.members[name] = nil }
    return rest
  }

  func mapping(_ transform: (JSONValue) -> JSONValue) -> StoredRest {
    var mapped = self
    mapped.members = members.mapValues { Member(stored: transform($0.stored), read: $0.read.map(transform)) }
    return mapped
  }
}

/// A field's value beside the form it was stored in, for one whose newer values this build reads in part or not at all, which is no reason to hide the record. It
/// is written as it came until it is set to something else.
public struct Kept<Value: StoredValue & Hashable>: Hashable, Sendable {
  public var value: Value? {
    didSet { if value != oldValue { raw = nil } }
  }
  private var raw: JSONValue?

  public init(_ value: Value?) {
    self.value = value
  }

  init(stored: JSONValue?) {
    value = stored.flatMap(Value.init(stored:))
    if let stored, !stored.isNull, stored != value?.stored { raw = stored }
  }

  var stored: JSONValue? { raw ?? value?.stored }
  /// Whether there is something that this build reads nothing of.
  public var isUnknown: Bool { value == nil && raw != nil }

  func mapping(_ transform: (JSONValue) -> JSONValue) -> Kept { Kept(stored: stored.map(transform)) }
}

extension JSONValue {
  /// Every string in it, the names of members included.
  var strings: [String] {
    switch self {
    case .string(let text): [text]
    case .array(let elements): elements.flatMap(\.strings)
    case .object(let members): members.keys + members.values.flatMap(\.strings)
    case .null, .bool, .int: []
    }
  }

  /// With every string in it, and every name of a member, passed through `transform`: how ids are followed in what this build cannot read.
  func mappingStrings(_ transform: (String) -> String) -> JSONValue {
    switch self {
    case .string(let text): .string(transform(text))
    case .array(let elements): .array(elements.map { $0.mappingStrings(transform) })
    case .object(let members): .object(Dictionary(members.map { (transform($0.key), $0.value.mappingStrings(transform)) }) { first, _ in first })
    case .null, .bool, .int: self
    }
  }
}
