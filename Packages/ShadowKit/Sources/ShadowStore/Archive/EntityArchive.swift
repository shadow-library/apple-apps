import Foundation
import ShadowCore

public struct ArchivedKind: Codable, Equatable, Sendable {
  public let kind: String
  public let syncClass: String
  public let shape: String
  public let entries: [ArchivedEntry]

  public init(kind: String, syncClass: String, shape: String, entries: [ArchivedEntry]) {
    self.kind = kind
    self.syncClass = syncClass
    self.shape = shape
    self.entries = entries
  }
}

public struct ArchivedEntry: Codable, Equatable, Sendable {
  public let key: String
  public var fields: [String: JSONValue]?
  public var item: [String: JSONValue]?
  public var clock: String?
  public var head: String?
  public var revisions: [ArchivedRevision]?

  public init(key: String, fields: [String: JSONValue]? = nil, item: [String: JSONValue]? = nil, clock: String? = nil, head: String? = nil, revisions: [ArchivedRevision]? = nil) {
    self.key = key
    self.fields = fields
    self.item = item
    self.clock = clock
    self.head = head
    self.revisions = revisions
  }
}

public struct ArchivedRevision: Codable, Equatable, Sendable {
  public let id: String
  public let parent: String?
  public let generation: Int64
  public let body: JSONValue
  public let created: String

  public init(id: String, parent: String?, generation: Int64, body: JSONValue, created: String) {
    self.id = id
    self.parent = parent
    self.generation = generation
    self.body = body
    self.created = created
  }
}

public enum EntityArchiveError: ShadowError, Equatable {
  case unknownKind(String)
  case syncClassMismatch(kind: String, found: String)
  case shapeMismatch(kind: String, found: String)
  case malformedEntry(kind: String, key: String)

  public var code: String {
    switch self {
    case .unknownKind: "entity_archive.unknown_kind"
    case .syncClassMismatch: "entity_archive.sync_class_mismatch"
    case .shapeMismatch: "entity_archive.shape_mismatch"
    case .malformedEntry: "entity_archive.malformed_entry"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .unknownKind(let kind): "Kind \(kind) is not one this build holds."
    case .syncClassMismatch(let kind, let found): "Kind \(kind) is not of sync class \(found)."
    case .shapeMismatch(let kind, let found): "Kind \(kind) is not shaped \(found)."
    case .malformedEntry(let kind, let key): "\(kind)/\(key) is not shaped as its kind is archived."
    }
  }
}

/// Entities as a store holds them, in a form a file keeps and a later build reads: fields, appended items and revisions exactly as stored, each kind named with its
/// shape and sync class so a reader checks them against its own registry before anything is written.
public enum EntityArchive {
  public static func kinds(
    of schemas: [EntitySchema], in transaction: borrowing ReadTransaction, including include: (EntityRef, EntityState) -> Bool
  ) throws(StoreError) -> [ArchivedKind] {
    var kinds = [ArchivedKind]()
    for schema in schemas {
      let entries = try transaction.states(ofKind: schema.kind, scope: .vault).sorted { $0.ref < $1.ref }.compactMap { member in
        include(member.ref, member.state) ? entry(of: member.ref, member.state) : nil
      }
      kinds.append(ArchivedKind(kind: schema.kind.rawValue, syncClass: schema.syncClass.rawValue, shape: shapeName(schema.shape), entries: entries))
    }
    return kinds
  }

  public static func entities(of kinds: [ArchivedKind], registry: SchemaRegistry) throws(EntityArchiveError) -> [ImportedEntity] {
    var ordered = [(clock: HLCTimestamp?, entity: ImportedEntity)]()
    for section in kinds {
      guard let kind = EntityKind(section.kind), let schema = registry[kind] else { throw .unknownKind(section.kind) }
      guard schema.syncClass.rawValue == section.syncClass else { throw .syncClassMismatch(kind: section.kind, found: section.syncClass) }
      guard shapeName(schema.shape) == section.shape else { throw .shapeMismatch(kind: section.kind, found: section.shape) }
      for entry in section.entries { ordered.append(try imported(entry, of: kind, shape: schema.shape)) }
    }
    return ordered.sorted { first, second in
      guard let one = first.clock, let other = second.clock, one != other else { return first.entity.ref < second.entity.ref }
      return one < other
    }
    .map(\.entity)
  }

  private static func imported(_ entry: ArchivedEntry, of kind: EntityKind, shape: EntityShape) throws(EntityArchiveError) -> (HLCTimestamp?, ImportedEntity) {
    let malformed = EntityArchiveError.malformedEntry(kind: kind.rawValue, key: entry.key)
    guard let key = EntityKey(entry.key) else { throw malformed }
    let ref = EntityRef(kind: kind, key: key)
    switch shape {
    case .record:
      guard let fields = entry.fields, entry.item == nil, entry.head == nil, entry.revisions == nil else { throw malformed }
      return (nil, .record(ref, fields: fields))
    case .appended:
      guard let item = entry.item, let text = entry.clock, let clock = HLCTimestamp(text), entry.fields == nil, entry.head == nil, entry.revisions == nil else { throw malformed }
      return (clock, .appended(ref, item: item))
    case .revisioned:
      guard entry.item == nil, entry.clock == nil else { throw malformed }
      var revisions = [ImportedRevision]()
      for revision in entry.revisions ?? [] {
        guard let created = HLCTimestamp(revision.created) else { throw malformed }
        revisions.append(ImportedRevision(id: revision.id, parent: revision.parent, body: revision.body, generation: revision.generation, created: created))
      }
      return (nil, .revisioned(ref, fields: entry.fields ?? [:], head: entry.head, revisions: revisions))
    }
  }

  private static func entry(of ref: EntityRef, _ state: EntityState) -> ArchivedEntry? {
    var entry = ArchivedEntry(key: ref.key.rawValue)
    switch state {
    case .purged:
      return nil
    case .record(let record):
      entry.fields = values(record.fields)
    case .appended(let appended):
      entry.item = appended.item
      entry.clock = appended.clock.description
    case .revisioned(let document):
      entry.fields = values(document.fields)
      entry.head = document.headRevision
      entry.revisions = document.revisions.map { id, item in
        ArchivedRevision(id: id.value, parent: item.parent, generation: item.generation, body: item.body, created: item.created.description)
      }
      .sorted { ($0.generation, $0.id) < ($1.generation, $1.id) }
    }
    return entry
  }

  private static func values(_ fields: [ExactString: FieldState]) -> [String: JSONValue] {
    Dictionary(fields.map { ($0.key.value, $0.value.value) }) { first, _ in first }
  }

  private static func shapeName(_ shape: EntityShape) -> String {
    switch shape {
    case .record: "record"
    case .appended: "appended"
    case .revisioned: "revisioned"
    }
  }
}
