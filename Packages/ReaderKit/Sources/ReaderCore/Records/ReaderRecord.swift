import Foundation
import ShadowCore
import ShadowStore

public protocol ReaderRecordSource: ~Copyable {
  func state(of ref: EntityRef, scope: StateScope) throws(StoreError) -> EntityState?
  func states(ofKind kind: EntityKind, scope: StateScope) throws(StoreError) -> [(ref: EntityRef, state: EntityState)]
}

extension ReadTransaction: ReaderRecordSource {}
extension WriteTransaction: ReaderRecordSource {}

public struct ReaderEntry<Record: Sendable & Equatable>: Sendable, Equatable {
  public let record: Record
  public let isRemoved: Bool

  public init(record: Record, isRemoved: Bool) {
    self.record = record
    self.isRemoved = isRemoved
  }
}

public enum ReaderReading<Entry: Sendable & Equatable>: Sendable, Equatable {
  case absent
  case readable(Entry)
  case unreadable(ReaderUnreadable)

  public var entry: Entry? {
    guard case .readable(let entry) = self else { return nil }
    return entry
  }
}

public struct ReaderListing<Entry: Sendable & Equatable>: Sendable, Equatable {
  public let entries: [Entry]
  public let unreadable: Int

  public init(entries: [Entry], unreadable: Int) {
    self.entries = entries
    self.unreadable = unreadable
  }
}

public protocol ReaderRecord: Sendable, Equatable {
  associatedtype Field: ReaderField

  static var kind: ReaderKind { get }

  var ref: EntityRef { get }
  var members: ReaderMembers<Field> { get }
  var identityMembers: [String: JSONValue] { get }

  init(ref: EntityRef, reading reader: ReaderMemberReader<Field>) throws(ReaderUnreadable)
}

public protocol IdentifiedReaderRecord: ReaderRecord {
  var id: UUID { get }

  init(id: UUID, reading reader: ReaderMemberReader<Field>) throws(ReaderUnreadable)
}

public protocol KeyedReaderRecord: ReaderRecord {
  var key: ReaderKey { get }

  init(key: ReaderKey, reading reader: ReaderMemberReader<Field>) throws(ReaderUnreadable)
}

public protocol RemovableReaderRecord: ReaderRecord {}

extension ReaderRecord {
  public static func reading(_ state: EntityState?, of ref: EntityRef) -> ReaderReading<ReaderEntry<Self>> {
    let reader: ReaderMemberReader<Field>
    switch state {
    case nil, .purged:
      return .absent
    case .record(let record):
      reader = ReaderMemberReader(record.fields.mapValues(\.value))
    case .revisioned, .appended:
      return .unreadable(.wrongShape)
    }
    do throws(ReaderUnreadable) {
      let removed = try removal(in: reader)
      return .readable(ReaderEntry(record: try Self(ref: ref, reading: reader), isRemoved: removed))
    } catch {
      return .unreadable(error)
    }
  }

  public static func read<Source: ReaderRecordSource & ~Copyable>(_ ref: EntityRef, in source: borrowing Source) throws(StoreError) -> ReaderReading<ReaderEntry<Self>> {
    reading(try source.state(of: ref, scope: .vault), of: ref)
  }

  public static func listing<Source: ReaderRecordSource & ~Copyable>(in source: borrowing Source) throws(StoreError) -> ReaderListing<ReaderEntry<Self>> {
    var entries = [ReaderEntry<Self>]()
    var unreadable = 0
    for (ref, state) in try source.states(ofKind: kind.entityKind, scope: .vault) {
      switch reading(state, of: ref) {
      case .absent: continue
      case .readable(let entry): entries.append(entry)
      case .unreadable: unreadable += 1
      }
    }
    return ReaderListing(entries: entries.sorted { $0.record.ref < $1.record.ref }, unreadable: unreadable)
  }

  @discardableResult
  public func create(in transaction: inout WriteTransaction) throws(ReaderRecordError) -> ChangeRecord {
    try validate()
    var values = members.values.merging(identityMembers) { $1 }
    if ReaderSchemaRules.isRemovable(Self.kind) { values[CommonField.removed.rawValue] = .bool(false) }
    do throws(StoreError) {
      return try transaction.set(ref, values)
    } catch {
      throw .store(error)
    }
  }

  @discardableResult
  public func save(in transaction: inout WriteTransaction) throws(ReaderRecordError) -> ChangeRecord? {
    let reading: ReaderReading<ReaderEntry<Self>>
    do throws(StoreError) {
      reading = try Self.read(ref, in: transaction)
    } catch {
      throw .store(error)
    }
    switch reading {
    case .absent: return try create(in: &transaction)
    case .unreadable(let reason): throw .unreadable(ref, reason)
    case .readable(let entry): return try Self.write(self, over: entry.record, in: &transaction)
    }
  }

  @discardableResult
  public static func edit(_ ref: EntityRef, in transaction: inout WriteTransaction, _ change: (inout Self) throws(ReaderRecordError) -> Void) throws(ReaderRecordError)
    -> ChangeRecord?
  {
    let current = try present(ref, in: transaction).record
    var updated = current
    try change(&updated)
    guard updated.ref == ref else { throw .identityChanged(ref) }
    return try write(updated, over: current, in: &transaction)
  }

  static func present(_ ref: EntityRef, in transaction: borrowing WriteTransaction) throws(ReaderRecordError) -> ReaderEntry<Self> {
    let reading: ReaderReading<ReaderEntry<Self>>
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

  private static func write(_ updated: Self, over current: Self, in transaction: inout WriteTransaction) throws(ReaderRecordError) -> ChangeRecord? {
    try updated.validate()
    let before = current.members.values
    let after = updated.members.values
    var fields = [String: JSONValue]()
    for field in Field.allCases {
      let old = before[field.rawValue]
      let new = after[field.rawValue]
      guard !sameJSON(old, new) else { continue }
      if old != nil, ReaderSchemaRules.rule(of: kind, field: field.rawValue) == .firstWriterWins { throw .firstWriterField(kind: kind.rawValue, field: field.rawValue) }
      fields[field.rawValue] = new ?? .null
    }
    guard !fields.isEmpty else { return nil }
    do throws(StoreError) {
      return try transaction.set(updated.ref, fields)
    } catch {
      throw .store(error)
    }
  }

  func validate() throws(ReaderRecordError) {
    let stored = members.values.merging(identityMembers) { $1 }
    do throws(ReaderUnreadable) {
      let reader = ReaderMemberReader<Field>(Dictionary(uniqueKeysWithValues: stored.map { (ExactString($0.key), $0.value) }))
      guard try Self(ref: ref, reading: reader) == self else { throw .invalid(field: CommonField.naturalKey.rawValue) }
    } catch {
      throw .invalidRecord(ref, error)
    }
  }

  private static func removal(in reader: ReaderMemberReader<Field>) throws(ReaderUnreadable) -> Bool {
    guard let json = reader.common(.removed), !json.isNull else { return false }
    guard let flag = json.boolValue else { throw .invalid(field: CommonField.removed.rawValue) }
    return flag
  }
}

extension RemovableReaderRecord {
  @discardableResult
  public static func remove(_ ref: EntityRef, in transaction: inout WriteTransaction) throws(ReaderRecordError) -> ChangeRecord {
    try mark(ref, removed: true, in: &transaction)
  }

  @discardableResult
  public static func restore(_ ref: EntityRef, in transaction: inout WriteTransaction) throws(ReaderRecordError) -> ChangeRecord {
    try mark(ref, removed: false, in: &transaction)
  }

  private static func mark(_ ref: EntityRef, removed: Bool, in transaction: inout WriteTransaction) throws(ReaderRecordError) -> ChangeRecord {
    _ = try present(ref, in: transaction)
    do throws(StoreError) {
      return try transaction.set(ref, [CommonField.removed.rawValue: .bool(removed)])
    } catch {
      throw .store(error)
    }
  }
}

extension IdentifiedReaderRecord {
  public static func ref(_ id: UUID) -> EntityRef { EntityRef(kind: kind.entityKind, key: EntityKey(uuid: id)) }

  public var ref: EntityRef { Self.ref(id) }
  public var identityMembers: [String: JSONValue] { [:] }

  public init(ref: EntityRef, reading reader: ReaderMemberReader<Field>) throws(ReaderUnreadable) {
    guard ref.kind == Self.kind.entityKind, let id = UUID(uuidString: ref.key.rawValue), EntityKey(uuid: id) == ref.key else { throw .identity(ref) }
    try self.init(id: id, reading: reader)
  }

  public static func read<Source: ReaderRecordSource & ~Copyable>(id: UUID, in source: borrowing Source) throws(StoreError) -> ReaderReading<ReaderEntry<Self>> {
    try read(ref(id), in: source)
  }

  @discardableResult
  public static func edit(id: UUID, in transaction: inout WriteTransaction, _ change: (inout Self) throws(ReaderRecordError) -> Void) throws(ReaderRecordError)
    -> ChangeRecord?
  {
    try edit(ref(id), in: &transaction, change)
  }
}

extension IdentifiedReaderRecord where Self: RemovableReaderRecord {
  @discardableResult
  public static func remove(id: UUID, in transaction: inout WriteTransaction) throws(ReaderRecordError) -> ChangeRecord {
    try remove(ref(id), in: &transaction)
  }
}

extension KeyedReaderRecord {
  public var ref: EntityRef { key.ref }
  public var identityMembers: [String: JSONValue] { [CommonField.naturalKey.rawValue: key.stored] }

  public init(ref: EntityRef, reading reader: ReaderMemberReader<Field>) throws(ReaderUnreadable) {
    guard ref.kind == Self.kind.entityKind else { throw .identity(ref) }
    guard let stored = reader.common(.naturalKey) else { throw .missing(field: CommonField.naturalKey.rawValue) }
    try self.init(key: try ReaderKey(stored: stored, of: ref), reading: reader)
  }

  public static func read<Source: ReaderRecordSource & ~Copyable>(key: ReaderKey, in source: borrowing Source) throws(StoreError) -> ReaderReading<ReaderEntry<Self>> {
    try read(key.ref, in: source)
  }

  @discardableResult
  public static func edit(key: ReaderKey, in transaction: inout WriteTransaction, _ change: (inout Self) throws(ReaderRecordError) -> Void) throws(ReaderRecordError)
    -> ChangeRecord?
  {
    try edit(key.ref, in: &transaction, change)
  }

  public static func listing<Source: ReaderRecordSource & ~Copyable>(of novel: NovelID, in source: borrowing Source) throws(StoreError) -> ReaderListing<
    ReaderEntry<Self>
  > {
    let all = try listing(in: source)
    return ReaderListing(entries: all.entries.filter { $0.record.key.novel == novel }, unreadable: all.unreadable)
  }
}

func sameJSON(_ first: JSONValue?, _ second: JSONValue?) -> Bool {
  switch (first, second) {
  case (nil, nil): true
  case (let first?, let second?): CanonicalJSON.encode(first) == CanonicalJSON.encode(second)
  default: false
  }
}
