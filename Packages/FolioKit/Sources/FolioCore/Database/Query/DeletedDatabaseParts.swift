import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// What was deleted of a database and can be taken back: its properties, the choices of the properties it has, and its views.
public struct DeletedDatabaseParts: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.page, .cell, .property, .option, .view]

  public enum Part: Sendable, Equatable {
    case property(PropertyRecord)
    case option(OptionRecord, of: PropertyRecord)
    case view(ViewRecord)

    public var ref: EntityRef {
      switch self {
      case .property(let property): property.ref
      case .option(let option, _): option.ref
      case .view(let view): view.ref
      }
    }

    public var name: String {
      switch self {
      case .property(let property): property.name
      case .option(let option, _): option.name
      case .view(let view): view.name
      }
    }
  }

  /// The property that shows the same links from the other database, deleted as well, which comes back together with this one.
  public struct OtherSide: Sendable, Equatable {
    public let property: PropertyRecord
    public let database: PageLabel
    public let isLocked: Bool
  }

  public struct Item: Sendable, Equatable, Identifiable {
    public let part: Part
    /// Nil where only a backup knows of the deletion, which does not say when it was.
    public let deletedAt: Date?
    /// How many rows outside the trash show something for it once it is back. Nil for a view and for a property that is worked out.
    public let rows: Int?
    public let otherSide: OtherSide?

    public var id: EntityRef { part.ref }
  }

  /// Last deleted first, then those without a date by name. The two sides of a relation inside one database are one item, the side deleted last.
  public let items: [Item]

  /// Nil once the page is no database any more. The options of a deleted property are left out: those it had come back with it, and one deleted before is listed then.
  public static func load(of database: PageID, in reads: IndexReads) throws(FolioError) -> DeletedDatabaseParts? {
    guard let page = try reads.page(database), page.variant == .database else { return nil }
    let live = try reads.liveRows(of: database)
    var found = [(item: Item, clock: HLCTimestamp)]()
    let deleted = try reads.removed(PropertyRecord.self, owner: database.text).map { property throws(FolioError) in
      (property: property, side: try reads.deletedOtherSide(of: property.record))
    }
    let sides = Dictionary(uniqueKeysWithValues: deleted.map { ($0.property.record.id, $0.side?.record.id) })
    for (property, side) in deleted {
      if let side, sides[side.record.id] == property.record.id, property.isOlder(than: side) { continue }
      let rows = try reads.rows(holding: property.record, beside: side?.record, among: live)
      let other = try side.map(reads.otherSide)
      found.append((Item(part: .property(property.record), deletedAt: property.deletedAt, rows: rows, otherSide: other), property.clock))
    }
    for view in try reads.removed(ViewRecord.self, owner: database.text) {
      found.append((Item(part: .view(view.record), deletedAt: view.deletedAt, rows: nil, otherSide: nil), view.clock))
    }
    for property in try reads.properties(of: database) where property.type.known?.hasOptions == true {
      let options = try reads.removed(OptionRecord.self, owner: property.id.text)
      guard !options.isEmpty else { continue }
      let counts = try reads.rows(holdingOptionsOf: property, and: options.map(\.record), among: live)
      for option in options {
        let item = Item(part: .option(option.record, of: property), deletedAt: option.deletedAt, rows: counts[option.record.id] ?? 0, otherSide: nil)
        found.append((item, option.clock))
      }
    }
    return DeletedDatabaseParts(items: found.sorted(by: Self.precedes).map(\.item))
  }

  private static func precedes(_ first: (item: Item, clock: HLCTimestamp), _ second: (item: Item, clock: HLCTimestamp)) -> Bool {
    switch (first.item.deletedAt, second.item.deletedAt) {
    case (nil, nil): (OptionList.key(first.item.part.name), first.item.id.key.rawValue) < (OptionList.key(second.item.part.name), second.item.id.key.rawValue)
    case (nil, _): false
    case (_, nil): true
    default: first.clock > second.clock
    }
  }
}

/// A record that was removed and is still there, with the clock of its removal.
struct RemovedRecord<Record: RemovableFolioRecord>: Sendable, Equatable {
  let record: Record
  let clock: HLCTimestamp

  /// A backup writes what it brings back with a stamp, which says when the backup was made.
  var deletedAt: Date? { clock.isStamped ? nil : clock.date }

  func isOlder(than other: RemovedRecord) -> Bool { (clock, record.ref.key) < (other.clock, other.record.ref.key) }
}

extension IndexReads {
  func removed<Record: RemovableFolioRecord>(_: Record.Type, _ ref: EntityRef) throws(FolioError) -> RemovedRecord<Record>? {
    let state = try run { database in try ReadTransaction(database: database, registry: FolioSchema.registry).state(of: ref) }
    guard case .record(let fields) = state, let removed = fields[field: CommonField.removed.rawValue], let entry = Record.reading(state, of: ref).entry, entry.isRemoved else {
      return nil
    }
    return RemovedRecord(record: entry.record, clock: removed.clock)
  }

  func removed<Record: RemovableFolioRecord>(_: Record.Type, owner: String) throws(FolioError) -> [RemovedRecord<Record>] {
    let keys = try run { database in
      try String.fetchAll(database, sql: "SELECT key FROM \(RemovedTable.name) WHERE owner = ? AND kind = ? ORDER BY key", arguments: [owner, Record.kind.rawValue])
    }
    let refs = keys.compactMap { EntityKey($0) }.map { EntityRef(kind: Record.kind.entityKind, key: $0) }
    return try refs.map { ref throws(FolioError) in try removed(Record.self, ref) }.compactMap(\.self)
  }

  /// The other side of a two-way relation when that is deleted too: the one whose links the property shows, or else the one deleted last that showed the links it
  /// holds. Nil while another side is there.
  func deletedOtherSide(of property: PropertyRecord) throws(FolioError) -> RemovedRecord<PropertyRecord>? {
    guard property.type == .relation, let related = property.config.relatedDatabase, try page(related) != nil, try nearSide(of: property) == nil else { return nil }
    if let id = property.config.mirrors, let near = try removed(PropertyRecord.self, id.ref), near.record.isPaired(with: property),
      try !followsAnother(near.record, than: property.id)
    {
      return near
    }
    guard try !followsAnother(property), try farSides(of: property).isEmpty else { return nil }
    let sides = try removed(PropertyRecord.self, owner: related.text).filter { $0.record.config.mirrors == property.id && $0.record.isPaired(with: property) }
    return sides.max { $0.isOlder(than: $1) }
  }

  /// Whether the property names one that is there as the holder of its links, so that no third one can name it (`nearSide`).
  private func followsAnother(_ property: PropertyRecord, than other: PropertyID? = nil) throws(FolioError) -> Bool {
    guard let id = property.config.mirrors, id != other else { return false }
    return try self.property(id).map { $0.type == .relation } ?? false
  }

  fileprivate func otherSide(_ side: RemovedRecord<PropertyRecord>) throws(FolioError) -> DeletedDatabaseParts.OtherSide {
    let database = try page(side.record.database)
    return DeletedDatabaseParts.OtherSide(
      property: side.record, database: PageLabel(title: database?.title ?? "", icon: database?.icon), isLocked: database?.isLocked ?? false)
  }

  fileprivate func liveRows(of database: PageID) throws(FolioError) -> Set<PageID> {
    let sql = "SELECT key FROM \(IndexTable.name(of: .page)) WHERE owner = ? AND json_extract(members, '$.trashed') IS NULL"
    return Set(try run { connection in try String.fetchAll(connection, sql: sql, arguments: [ContainerKey.text(.database(database))]) }.compactMap { PageID($0) })
  }

  /// The rows that show something for a deleted property once it is back, together with its other side when that is deleted too. A link to a page that is gone or in the
  /// trash shows nothing.
  fileprivate func rows(holding property: PropertyRecord, beside other: PropertyRecord?, among live: Set<PageID>) throws(FolioError) -> Int? {
    guard property.type.known?.isComputed != true else { return nil }
    if let near = try nearSide(of: property) ?? other.flatMap({ $0.holdsLinks(of: property) ? $0 : nil }) {
      let links = try links(from: near).filter { live.contains($0.key) }
      let shown = try labels(of: links.values.joined(), in: property.database)
      return links.values.count { $0.contains { shown[$0] != nil } }
    }
    let cells = try cells(of: property).filter { live.contains($0.row) }.map(\.value)
    let shown = try labels(of: cells.flatMap(\.pages), in: property.database)
    if property.type == .relation {
      let related = property.config.relatedDatabase.map { ContainerKey.text(.database($0)) }
      return cells.count { $0.pages.contains { shown[$0].map { related == nil || $0.container == related } ?? false } }
    }
    // Read for every type, since a text that was a select shows the names of its choices.
    let options = OptionList(try self.options(of: property.id))
    return cells.count { $0.says(as: property.type.known, options) { property.type == .text ? shown[$0]?.label.title : nil } }
  }

  fileprivate func rows(holdingOptionsOf property: PropertyRecord, and removed: [OptionRecord], among live: Set<PageID>) throws(FolioError) -> [OptionID: Int] {
    guard let type = property.type.known else { return [:] }
    // A name that a live option has too means that one, as it will once the deleted one is back.
    let options = OptionList(try options(of: property.id) + removed)
    var counts = [OptionID: Int]()
    for (row, value) in try cells(of: property) where live.contains(row) {
      guard case .options(let held) = CellConversion.value(of: value, as: type, options: options) else { continue }
      for option in Set(held) { counts[option, default: 0] += 1 }
    }
    return counts
  }
}

extension PropertyRecord {
  /// Whether each leads into the database of the other.
  fileprivate func isPaired(with other: PropertyRecord) -> Bool {
    type == .relation && id != other.id && config.relatedDatabase == other.database && other.config.relatedDatabase == database
  }

  /// Whether its cells hold the links that the other side shows, as `nearSide` decides it.
  fileprivate func holdsLinks(of other: PropertyRecord) -> Bool { other.config.mirrors == id && (config.mirrors != other.id || id < other.id) }
}

extension CellValue {
  fileprivate var pages: [PageID] { if case .relation(let pages) = self { pages } else { [] } }

  /// Whether a cell shows something as a type, or at all for a type this build does not know. A box that is not checked says nothing.
  fileprivate func says(as type: PropertyType?, _ options: OptionList, title: (PageID) -> String?) -> Bool {
    guard let type else { return !isEmpty }
    let value = CellConversion.value(of: self, as: type, options: options, pageTitle: title)
    return value != .flag(false) && !value.isEmpty
  }
}
