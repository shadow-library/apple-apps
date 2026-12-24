import Foundation
import GRDB
import ShadowCore

/// A page as a relation or a rollup names it.
public struct PageLabel: Hashable, Sendable {
  public let title: String
  public let icon: PageIcon?

  public init(title: String, icon: PageIcon? = nil) {
    self.title = title
    self.icon = icon
  }
}

/// The columns of one database and their choices.
struct DatabaseShape: Sendable, Equatable {
  let id: PageID
  let properties: [PropertyRecord]
  let options: [PropertyID: OptionList]
  private let positions: [PropertyID: Int]

  init(id: PageID, properties: [PropertyRecord], options: [PropertyID: OptionList]) {
    self.id = id
    self.properties = properties
    self.options = options
    positions = Dictionary(uniqueKeysWithValues: properties.enumerated().map { ($1.id, $0) })
  }

  subscript(id: PropertyID) -> PropertyRecord? { positions[id].map { properties[$0] } }

  func options(of property: PropertyID) -> OptionList { options[property] ?? .empty }

  var optionNames: [OptionID: (name: String, position: Int)] {
    Dictionary(options.values.flatMap { $0.records.enumerated().map { ($1.id, (name: $1.name, position: $0)) } }) { first, _ in first }
  }
}

extension IndexReads {
  func shape(of database: PageID) throws(FolioError) -> DatabaseShape {
    let properties = try properties(of: database)
    let owned = "WHERE owner IN (SELECT key FROM \(IndexTable.name(of: .property)) WHERE owner = ?) ORDER BY owner, parent, rank, key"
    let options = Dictionary(grouping: try fetch(OptionRecord.self, owned, [database.text]), by: \.property)
    return DatabaseShape(id: database, properties: properties, options: options.mapValues { OptionList($0) })
  }

  /// The property whose cells hold the links that `property`, the far side of a two-way relation, shows. Nil for a property that holds its own, which one is
  /// whose other side is gone or points elsewhere. Of two that name each other the one with the lower id holds the links.
  func nearSide(of property: PropertyRecord) throws(FolioError) -> PropertyRecord? {
    guard property.type == .relation, let id = property.config.mirrors, id != property.id, let near = try self.property(id), near.type == .relation,
      near.config.relatedDatabase == property.database, property.config.relatedDatabase == near.database
    else { return nil }
    guard let next = near.config.mirrors else { return near }
    if next == property.id { return near.id < property.id ? near : nil }
    if let next = try self.property(next), next.type == .relation { return nil }
    return near
  }

  /// The properties of the related database that show the links `property` holds from their side.
  func farSides(of property: PropertyRecord) throws(FolioError) -> [PropertyRecord] {
    guard property.type == .relation, let related = property.config.relatedDatabase else { return [] }
    var sides = [PropertyRecord]()
    for candidate in try properties(of: related) where candidate.config.mirrors == property.id {
      if try nearSide(of: candidate)?.id == property.id { sides.append(candidate) }
    }
    return sides
  }

  /// Whether the page, or one it is inside, is in the trash or gone.
  func isTrashed(_ id: PageID) throws(FolioError) -> Bool {
    guard let page = try page(id), page.trashedAt == nil else { return true }
    return try ancestors(of: id).contains { $0.trashedAt != nil }
  }

  /// The titles and icons of pages that are there and not in the trash, with the container each is in. `database` is the one on screen, whose rows are named even
  /// when it is in the trash.
  func labels(of pages: some Sequence<PageID>, in database: PageID? = nil) throws(FolioError) -> [PageID: (label: PageLabel, container: String)] {
    let ids = Set(pages)
    guard !ids.isEmpty else { return [:] }
    let sql = """
      SELECT key, owner, json_extract(members, '$.title'), json_extract(members, '$.icon') FROM \(IndexTable.name(of: .page))
      WHERE key IN (SELECT value FROM json_each(?)) AND json_extract(members, '$.trashed') IS NULL
      """
    var labels = try run { database in
      var labels = [PageID: (label: PageLabel, container: String)](minimumCapacity: ids.count)
      let rows = try Row.fetchCursor(database, sql: sql, arguments: [Self.list(ids.map(\.text))])
      while let row = try rows.next() {
        guard let id = PageID(row[0] as String) else { continue }
        let title: String? = row[2]
        labels[id] = (PageLabel(title: title ?? "", icon: Self.value(PageIcon.self, row[3])), row[1])
      }
      return labels
    }
    for container in Set(labels.values.map(\.container)) {
      guard let owner = container.split(separator: ":").last.flatMap({ PageID(String($0)) }), owner != database, try page(owner) != nil, try isTrashed(owner) else { continue }
      labels = labels.filter { $0.value.container != container }
    }
    return labels
  }

  /// Texts as one argument that `json_each` spreads out again.
  static func list(_ texts: some Sequence<String>) -> String { String(decoding: CanonicalJSON.encode(.array(texts.map { .string($0) })), as: UTF8.self) }

  static func value<Value: StoredValue>(_: Value.Type, _ json: String?) -> Value? {
    json.flatMap { try? CanonicalJSON.decode(Data($0.utf8), mode: .lenient) }.flatMap(Value.init(stored:))
  }
}
