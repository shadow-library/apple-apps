import Foundation
import ShadowCore
import ShadowStore

public protocol FolioRecordSource: ~Copyable {
  func state(of ref: EntityRef, scope: StateScope) throws(StoreError) -> EntityState?
  func states(ofKind kind: EntityKind, scope: StateScope) throws(StoreError) -> [(ref: EntityRef, state: EntityState)]
}

extension ReadTransaction: FolioRecordSource {}
extension WriteTransaction: FolioRecordSource {}

public struct FolioEntry<Record: Sendable & Equatable>: Sendable, Equatable {
  public let record: Record
  public let isRemoved: Bool

  public init(record: Record, isRemoved: Bool) {
    self.record = record
    self.isRemoved = isRemoved
  }
}

/// A record may arrive from another device before the change that created it, so a state can lack required fields: it is unreadable for now, never an error.
public enum FolioReading<Record: Sendable & Equatable>: Sendable, Equatable {
  case absent
  case purged
  case readable(FolioEntry<Record>)
  case unreadable(FolioUnreadable)

  public var entry: FolioEntry<Record>? {
    guard case .readable(let entry) = self else { return nil }
    return entry
  }

  /// The record while it is not removed.
  public var live: Record? {
    guard let entry, !entry.isRemoved else { return nil }
    return entry.record
  }
}

public struct FolioMembers<Field: FolioField>: Sendable, Equatable {
  public private(set) var values: [String: JSONValue] = [:]

  public init() {}

  public mutating func put(_ field: Field, _ value: (some StoredValue)?) {
    values[field.rawValue] = value?.stored
  }

  mutating func put(_ field: Field, _ kept: Kept<some StoredValue>) { values[field.rawValue] = kept.stored }

  /// A setting still at its default is not written.
  public mutating func put(_ field: Field, unlessEmpty value: some StoredObject) {
    put(field, value.isEmpty ? nil : value)
  }
}

public struct FolioMemberReader<Field: FolioField>: Sendable {
  private let values: [ExactString: JSONValue]

  init(_ values: [ExactString: JSONValue]) {
    self.values = values
  }

  public func required<Value: StoredValue>(_ field: Field) throws(FolioUnreadable) -> Value {
    guard let json = values[ExactString(field.rawValue)] else { throw .missing(field: field.rawValue) }
    guard let value = Value(stored: json) else { throw .invalid(field: field.rawValue) }
    return value
  }

  public func optional<Value: StoredValue>(_ field: Field) throws(FolioUnreadable) -> Value? {
    guard let json = values[ExactString(field.rawValue)], !json.isNull else { return nil }
    guard let value = Value(stored: json) else { throw .invalid(field: field.rawValue) }
    return value
  }

  func kept<Value>(_ field: Field) -> Kept<Value> { Kept(stored: values[ExactString(field.rawValue)]) }

  func common(_ field: CommonField) -> JSONValue? { values[ExactString(field.rawValue)] }
}

public protocol FolioRecord: Sendable, Equatable {
  associatedtype Field: FolioField

  static var kind: FolioKind { get }

  var ref: EntityRef { get }
  var members: FolioMembers<Field> { get }
  var identityMembers: [String: JSONValue] { get }

  init(ref: EntityRef, reading reader: FolioMemberReader<Field>) throws(FolioUnreadable)
}

public protocol IdentifiedFolioRecord: FolioRecord, Identifiable where ID == FolioID<Scope> {
  associatedtype Scope: FolioScope

  init(id: FolioID<Scope>, reading reader: FolioMemberReader<Field>) throws(FolioUnreadable)
}

public protocol KeyedFolioRecord: FolioRecord {
  var key: FolioKey { get }

  init(key: FolioKey, reading reader: FolioMemberReader<Field>) throws(FolioUnreadable)
}

public protocol RemovableFolioRecord: FolioRecord {}

extension FolioRecord {
  public static func reading(_ state: EntityState?, of ref: EntityRef) -> FolioReading<Self> {
    let reader: FolioMemberReader<Field>
    switch state {
    case nil: return .absent
    case .purged: return .purged
    case .record(let record): reader = FolioMemberReader(record.fields.mapValues(\.value))
    case .revisioned, .appended: return .unreadable(.wrongShape)
    }
    do throws(FolioUnreadable) {
      let removed = CommonField.isRemoved(reader.common(.removed))
      return .readable(FolioEntry(record: try Self(ref: ref, reading: reader), isRemoved: removed))
    } catch {
      return .unreadable(error)
    }
  }

  public static func read<Source: FolioRecordSource & ~Copyable>(_ ref: EntityRef, in source: borrowing Source) throws(FolioError) -> FolioReading<Self> {
    do throws(StoreError) {
      return reading(try source.state(of: ref, scope: .vault), of: ref)
    } catch {
      throw .wrapping(error)
    }
  }

  /// Loads every record of the kind: only for kinds a workspace has few of.
  public static func listing<Source: FolioRecordSource & ~Copyable>(in source: borrowing Source) throws(FolioError) -> [FolioEntry<Self>] {
    do throws(StoreError) {
      return try source.states(ofKind: kind.entityKind, scope: .vault).compactMap { reading($0.state, of: $0.ref).entry }
    } catch {
      throw .wrapping(error)
    }
  }

  @discardableResult
  public func create(in transaction: inout WriteTransaction) throws(FolioError) -> ChangeRecord {
    try validate()
    return try Self.set(ref, members.values.merging(identityMembers) { $1 }, in: &transaction)
  }

  /// Writes only the fields that differ, since a rewritten field would win over another device's newer edit of it.
  @discardableResult
  public func save(in transaction: inout WriteTransaction) throws(FolioError) -> ChangeRecord? {
    switch try Self.read(ref, in: transaction) {
    case .absent: return try create(in: &transaction)
    case .purged: throw .absent(ref)
    case .unreadable(let reason): throw .unreadable(ref, reason)
    case .readable(let entry): return try Self.write(self, over: entry.record, in: &transaction)
    }
  }

  @discardableResult
  public static func edit(_ ref: EntityRef, in transaction: inout WriteTransaction, _ change: (inout Self) throws(FolioError) -> Void) throws(FolioError) -> ChangeRecord? {
    let current = try present(ref, in: transaction).record
    var updated = current
    try change(&updated)
    precondition(updated.ref == ref, "An edit of \(ref.kind)/\(ref.key) changed what identifies it")
    return try write(updated, over: current, in: &transaction)
  }

  public static func present<Source: FolioRecordSource & ~Copyable>(_ ref: EntityRef, in source: borrowing Source) throws(FolioError) -> FolioEntry<Self> {
    switch try read(ref, in: source) {
    case .absent, .purged: throw .absent(ref)
    case .unreadable(let reason): throw .unreadable(ref, reason)
    case .readable(let entry): return entry
    }
  }

  /// Says what was seen of the record, so that a device where the owner did something to it since can keep that (`LostPages`).
  public static func purge(_ ref: EntityRef, in transaction: inout WriteTransaction) throws(FolioError) {
    do throws(StoreError) {
      _ = try transaction.purge(ref, statingSeen: true)
    } catch {
      throw .wrapping(error)
    }
  }

  /// Writes a record that several devices each make anew: only what nobody has written since, and not what is there already. Nothing for one that was deleted for good.
  func fill(removed: JSONValue?, in transaction: inout WriteTransaction) throws(FolioError) {
    var fields = members.values.merging(identityMembers) { $1 }
    fields[CommonField.removed.rawValue] = removed
    let stamp = WriteStamp.recovered(ref, saying: fields)
    do throws(StoreError) {
      switch try transaction.state(of: ref) {
      case .record(let held):
        fields = fields.filter { name, value in held.fields[ExactString(name)].map { $0.clock.isStamped && !sameJSON($0.value, value) } ?? true }
      case nil: break
      case .purged, .revisioned, .appended: return
      }
    } catch {
      throw .wrapping(error)
    }
    guard !fields.isEmpty else { return }
    let written = fields
    try transaction.stamped(as: stamp) { transaction throws(FolioError) in _ = try Self.set(ref, written, in: &transaction) }
  }

  private static func write(_ updated: Self, over current: Self, in transaction: inout WriteTransaction) throws(FolioError) -> ChangeRecord? {
    let before = current.members.values
    let after = updated.members.values
    var fields = [String: JSONValue]()
    for field in Field.allCases {
      let old = before[field.rawValue]
      let new = after[field.rawValue]
      guard !sameJSON(old, new) else { continue }
      if old != nil, FolioSchemaRules.rule(of: kind, field: field.rawValue) == .firstWriterWins { throw .firstWriterField(kind: kind, field: field.rawValue) }
      fields[field.rawValue] = new ?? .null
    }
    guard !fields.isEmpty else { return nil }
    try updated.validate()
    return try set(updated.ref, fields, in: &transaction)
  }

  fileprivate static func set(_ ref: EntityRef, _ fields: [String: JSONValue], in transaction: inout WriteTransaction) throws(FolioError) -> ChangeRecord {
    do throws(StoreError) {
      return try transaction.set(ref, fields)
    } catch {
      throw .wrapping(error)
    }
  }

  private func validate() throws(FolioError) {
    let stored = members.values.merging(identityMembers) { $1 }
    do throws(FolioUnreadable) {
      let reader = FolioMemberReader<Field>(Dictionary(uniqueKeysWithValues: stored.map { (ExactString($0.key), $0.value) }))
      guard try Self(ref: ref, reading: reader) == self else { throw .invalid(field: "value") }
    } catch {
      throw .invalidRecord(ref, error)
    }
  }
}

extension RemovableFolioRecord {
  public static func remove(_ ref: EntityRef, in transaction: inout WriteTransaction) throws(FolioError) {
    try mark(ref, removed: true, in: &transaction)
  }

  public static func restore(_ ref: EntityRef, in transaction: inout WriteTransaction) throws(FolioError) {
    try mark(ref, removed: false, in: &transaction)
  }

  /// Writes the record as it is and makes it live again if it was removed.
  public func put(in transaction: inout WriteTransaction) throws(FolioError) {
    let removed = try Self.read(ref, in: transaction).entry?.isRemoved ?? false
    try save(in: &transaction)
    if removed { try Self.restore(ref, in: &transaction) }
  }

  private static func mark(_ ref: EntityRef, removed: Bool, in transaction: inout WriteTransaction) throws(FolioError) {
    guard try present(ref, in: transaction).isRemoved != removed else { return }
    _ = try set(ref, [CommonField.removed.rawValue: .bool(removed)], in: &transaction)
  }
}

extension IdentifiedFolioRecord {
  public var ref: EntityRef { id.ref }
  public var identityMembers: [String: JSONValue] { [:] }

  public init(ref: EntityRef, reading reader: FolioMemberReader<Field>) throws(FolioUnreadable) {
    guard let id = FolioID<Scope>(ref) else { throw .identity(ref) }
    try self.init(id: id, reading: reader)
  }

  public static func read<Source: FolioRecordSource & ~Copyable>(_ id: FolioID<Scope>, in source: borrowing Source) throws(FolioError) -> FolioReading<Self> {
    try read(id.ref, in: source)
  }

  /// The record, removed or not; throws when it is not there.
  public static func present<Source: FolioRecordSource & ~Copyable>(_ id: FolioID<Scope>, in source: borrowing Source) throws(FolioError) -> Self {
    try present(id.ref, in: source).record
  }

  @discardableResult
  public static func edit(_ id: FolioID<Scope>, in transaction: inout WriteTransaction, _ change: (inout Self) throws(FolioError) -> Void) throws(FolioError) -> ChangeRecord? {
    try edit(id.ref, in: &transaction, change)
  }
}

extension IdentifiedFolioRecord where Self: RemovableFolioRecord {
  public static func remove(_ id: FolioID<Scope>, in transaction: inout WriteTransaction) throws(FolioError) { try remove(id.ref, in: &transaction) }
  public static func restore(_ id: FolioID<Scope>, in transaction: inout WriteTransaction) throws(FolioError) { try restore(id.ref, in: &transaction) }
}

extension KeyedFolioRecord {
  public var ref: EntityRef { key.ref }
  public var identityMembers: [String: JSONValue] { [CommonField.naturalKey.rawValue: key.stored] }

  public init(ref: EntityRef, reading reader: FolioMemberReader<Field>) throws(FolioUnreadable) {
    guard ref.kind == Self.kind.entityKind else { throw .identity(ref) }
    guard let stored = reader.common(.naturalKey) else { throw .missing(field: CommonField.naturalKey.rawValue) }
    try self.init(key: try FolioKey(stored: stored, of: ref), reading: reader)
  }

  public static func read<Source: FolioRecordSource & ~Copyable>(_ key: FolioKey, in source: borrowing Source) throws(FolioError) -> FolioReading<Self> {
    try read(key.ref, in: source)
  }
}

/// Compared by bytes, as the store does: Swift strings that differ only in Unicode normalization are equal.
func sameJSON(_ first: JSONValue?, _ second: JSONValue?) -> Bool {
  switch (first, second) {
  case (nil, nil): true
  case (let first?, let second?): CanonicalJSON.encode(first) == CanonicalJSON.encode(second)
  default: false
  }
}
