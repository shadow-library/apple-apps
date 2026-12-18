import Foundation
import ShadowCore
import ShadowStore

public protocol RecordSource: ~Copyable {
  func state(of ref: EntityRef, scope: StateScope) throws(StoreError) -> EntityState?
  func states(ofKind kind: EntityKind, scope: StateScope) throws(StoreError) -> [(ref: EntityRef, state: EntityState)]
}

extension ReadTransaction: RecordSource {}
extension WriteTransaction: RecordSource {}

public struct AccrueEntry<Record: Sendable & Equatable>: Sendable, Equatable {
  public let record: Record
  public let isRemoved: Bool

  public init(record: Record, isRemoved: Bool) {
    self.record = record
    self.isRemoved = isRemoved
  }
}

public enum AccrueReading<Entry: Sendable & Equatable>: Sendable, Equatable {
  case absent
  case readable(Entry)
  case unreadable(AccrueUnreadable)

  public var entry: Entry? {
    guard case .readable(let entry) = self else { return nil }
    return entry
  }
}

public struct AccrueListing<Entry: Sendable & Equatable>: Sendable, Equatable {
  public let entries: [Entry]
  public let unreadable: Int

  public init(entries: [Entry], unreadable: Int) {
    self.entries = entries
    self.unreadable = unreadable
  }
}

/// A record-shaped kind written through `create`, `edit` and, where the kind declares it, `remove` and `restore`; never through raw fields.
public protocol AccrueRecord: Sendable, Equatable {
  associatedtype Field: AccrueField

  static var kind: AccrueKind { get }

  var ref: EntityRef { get }
  var members: RecordMembers<Field> { get }
  var identityMembers: [String: JSONValue] { get }
  var body: JSONValue? { get }

  init(ref: EntityRef, reading reader: MemberReader<Field>) throws(AccrueUnreadable)
}

public protocol RecordIdentifier: Hashable, Sendable, StoredValue {
  var recordUUID: UUID { get }

  init(recordUUID: UUID)
}

extension UUID: RecordIdentifier {
  public var recordUUID: UUID { self }

  public init(recordUUID: UUID) {
    self = recordUUID
  }
}

public protocol IdentifiedRecord: AccrueRecord {
  associatedtype Identifier: RecordIdentifier

  var id: Identifier { get }

  init(id: Identifier, reading reader: MemberReader<Field>) throws(AccrueUnreadable)
}

public protocol NaturalKeyRecord: AccrueRecord {
  var key: AccrueKey { get }

  init(key: AccrueKey, reading reader: MemberReader<Field>) throws(AccrueUnreadable)
}

public protocol RemovableAccrueRecord: AccrueRecord {}

extension AccrueRecord {
  public var body: JSONValue? { nil }

  public static func reading(_ state: EntityState?, of ref: EntityRef) -> AccrueReading<AccrueEntry<Self>> {
    let reader: MemberReader<Field>
    switch state {
    case nil, .purged:
      return .absent
    case .record(let record):
      reader = MemberReader(record.fields.mapValues(\.value))
    case .revisioned(let document):
      reader = MemberReader(document.fields.mapValues(\.value), body: document.headRevision.flatMap { document.revisions[ExactString($0)]?.body })
    case .appended:
      return .unreadable(.wrongShape)
    }
    do throws(AccrueUnreadable) {
      let removed = try removal(in: reader)
      return .readable(AccrueEntry(record: try Self(ref: ref, reading: reader), isRemoved: removed))
    } catch {
      return .unreadable(error)
    }
  }

  public static func read<Source: RecordSource & ~Copyable>(_ ref: EntityRef, in source: borrowing Source) throws(StoreError) -> AccrueReading<AccrueEntry<Self>> {
    reading(try source.state(of: ref, scope: .vault), of: ref)
  }

  public static func listing<Source: RecordSource & ~Copyable>(in source: borrowing Source) throws(StoreError) -> AccrueListing<AccrueEntry<Self>> {
    var entries = [AccrueEntry<Self>]()
    var unreadable = 0
    for (ref, state) in try source.states(ofKind: kind.entityKind, scope: .vault) {
      switch reading(state, of: ref) {
      case .absent: continue
      case .readable(let entry): entries.append(entry)
      case .unreadable: unreadable += 1
      }
    }
    return AccrueListing(entries: entries.sorted { $0.record.ref < $1.record.ref }, unreadable: unreadable)
  }

  @discardableResult
  public func create(in transaction: inout WriteTransaction) throws(AccrueRecordError) -> [ChangeRecord] {
    try create(storedMembers, in: &transaction)
  }

  /// Writes the record without marking it present, so a removal made on a device whose writes have not arrived yet stays in force after the merge.
  @discardableResult
  func createKeepingRemoval(in transaction: inout WriteTransaction) throws(AccrueRecordError) -> [ChangeRecord] {
    try create(members.values.merging(identityMembers) { $1 }, in: &transaction)
  }

  /// Writes only the first-writer members, without marking the record present, so a device that has not received the owner's edits and removal yet
  /// writes nothing that could revert or undo them, whichever clock is later.
  @discardableResult
  func createKeepingRemovalAndEdits(in transaction: inout WriteTransaction) throws(AccrueRecordError) -> ChangeRecord {
    let fields = members.values.filter { AccrueSchema.rule(of: Self.kind, field: $0.key) == .firstWriterWins }.merging(identityMembers) { $1 }
    do throws(StoreError) {
      return try transaction.set(ref, fields)
    } catch {
      throw .store(error)
    }
  }

  /// Writes every member but `omitted`, without marking the record present, so a device that has not received another's write of an omitted field
  /// never reverts it, whichever clock is later; the record's reader takes an absent omitted field as its default.
  @discardableResult
  func createOmitting(_ omitted: [Field], in transaction: inout WriteTransaction) throws(AccrueRecordError) -> ChangeRecord {
    var fields = members.values.merging(identityMembers) { $1 }
    for field in omitted { fields[field.rawValue] = nil }
    do throws(StoreError) {
      return try transaction.set(ref, fields)
    } catch {
      throw .store(error)
    }
  }

  private func create(_ fields: [String: JSONValue], in transaction: inout WriteTransaction) throws(AccrueRecordError) -> [ChangeRecord] {
    do throws(StoreError) {
      var changes = [try transaction.set(ref, fields)]
      if let body { changes.append(try transaction.revise(ref, body: body).record) }
      return changes
    } catch {
      throw .store(error)
    }
  }

  /// Writes only the members `change` altered; a first-writer field that already holds a value cannot be altered.
  @discardableResult
  public static func edit(_ ref: EntityRef, in transaction: inout WriteTransaction, _ change: (inout Self) throws(AccrueRecordError) -> Void) throws(AccrueRecordError)
    -> [ChangeRecord]
  {
    let current = try present(ref, in: transaction).record
    var updated = current
    try change(&updated)
    guard updated.ref == ref else { throw .identityChanged(ref) }
    let before = current.members.values
    let after = updated.members.values
    var fields = [String: JSONValue]()
    for field in Field.allCases {
      let old = before[field.rawValue]
      let new = after[field.rawValue]
      guard !sameJSON(old, new) else { continue }
      if old != nil, AccrueSchema.rule(of: kind, field: field.rawValue) == .firstWriterWins { throw .firstWriterField(kind: kind.rawValue, field: field.rawValue) }
      fields[field.rawValue] = new ?? .null
    }
    do throws(StoreError) {
      var changes = [ChangeRecord]()
      if !fields.isEmpty { changes.append(try transaction.set(ref, fields)) }
      if let body = updated.body, !sameJSON(current.body, body) { changes.append(try transaction.revise(ref, body: body).record) }
      return changes
    } catch {
      throw .store(error)
    }
  }

  var storedMembers: [String: JSONValue] {
    var values = members.values.merging(identityMembers) { $1 }
    if AccrueSchema.isRemovable(Self.kind) { values[CommonField.removed.rawValue] = .bool(false) }
    return values
  }

  static func present(_ ref: EntityRef, in transaction: borrowing WriteTransaction) throws(AccrueRecordError) -> AccrueEntry<Self> {
    let reading: AccrueReading<AccrueEntry<Self>>
    do throws(StoreError) {
      reading = try read(ref, in: transaction)
    } catch {
      throw .store(error)
    }
    switch reading {
    case .absent: throw .absent(ref)
    case .unreadable(let reason): throw .unreadable(ref, reason)
    case .readable(let entry): return entry
    }
  }

  private static func removal(in reader: MemberReader<Field>) throws(AccrueUnreadable) -> Bool {
    guard let json = reader.common(.removed), !json.isNull else { return false }
    guard let flag = json.boolValue else { throw .invalid(field: CommonField.removed.rawValue) }
    return flag
  }
}

extension RemovableAccrueRecord {
  @discardableResult
  public static func remove(_ ref: EntityRef, in transaction: inout WriteTransaction) throws(AccrueRecordError) -> ChangeRecord {
    _ = try present(ref, in: transaction)
    do throws(StoreError) {
      return try transaction.set(ref, [CommonField.removed.rawValue: .bool(true)])
    } catch {
      throw .store(error)
    }
  }

  @discardableResult
  public static func restore(_ ref: EntityRef, in transaction: inout WriteTransaction) throws(AccrueRecordError) -> ChangeRecord {
    _ = try present(ref, in: transaction)
    do throws(StoreError) {
      return try transaction.set(ref, [CommonField.removed.rawValue: .bool(false)])
    } catch {
      throw .store(error)
    }
  }
}

extension IdentifiedRecord {
  public static func ref(_ id: Identifier) -> EntityRef { EntityRef(kind: kind.entityKind, key: EntityKey(uuid: id.recordUUID)) }

  public var ref: EntityRef { Self.ref(id) }
  public var identityMembers: [String: JSONValue] { [:] }

  public init(ref: EntityRef, reading reader: MemberReader<Field>) throws(AccrueUnreadable) {
    guard ref.kind == Self.kind.entityKind, let id = UUID(uuidString: ref.key.rawValue), EntityKey(uuid: id) == ref.key else { throw .identity(ref) }
    try self.init(id: Identifier(recordUUID: id), reading: reader)
  }

  public static func read<Source: RecordSource & ~Copyable>(id: Identifier, in source: borrowing Source) throws(StoreError) -> AccrueReading<AccrueEntry<Self>> {
    try read(ref(id), in: source)
  }

  @discardableResult
  public static func edit(id: Identifier, in transaction: inout WriteTransaction, _ change: (inout Self) throws(AccrueRecordError) -> Void) throws(AccrueRecordError)
    -> [ChangeRecord]
  {
    try edit(ref(id), in: &transaction, change)
  }
}

extension NaturalKeyRecord {
  public var ref: EntityRef { key.ref }
  public var identityMembers: [String: JSONValue] { [CommonField.naturalKey.rawValue: key.stored] }

  public init(ref: EntityRef, reading reader: MemberReader<Field>) throws(AccrueUnreadable) {
    guard ref.kind == Self.kind.entityKind else { throw .identity(ref) }
    guard let stored = reader.common(.naturalKey) else { throw .missing(field: CommonField.naturalKey.rawValue) }
    try self.init(key: try AccrueKey(stored: stored, of: ref), reading: reader)
  }

  public static func read<Source: RecordSource & ~Copyable>(key: AccrueKey, in source: borrowing Source) throws(StoreError) -> AccrueReading<AccrueEntry<Self>> {
    try read(key.ref, in: source)
  }
}

func sameJSON(_ first: JSONValue?, _ second: JSONValue?) -> Bool {
  switch (first, second) {
  case (nil, nil): true
  case (let first?, let second?): CanonicalJSON.encode(first) == CanonicalJSON.encode(second)
  default: false
  }
}
