import ShadowCore

/// Everything a row says, for the panel on the row's own page: every property in the owner's order, filled in or not, shown by a view or not.
public struct RowDetail: Sendable, Equatable {
  public struct Item: Sendable, Equatable, Identifiable {
    public let field: DatabaseField
    public let value: ComputedValue
    /// What the cell holds, with its styles and in whatever type it was entered; nil for an empty cell and one that is worked out.
    public let stored: CellValue?
    /// Set when the property is the far side of a two-way relation, which shows the other side's cells.
    public let nearSide: PropertyID?

    public var id: FieldKey { field.key }
  }

  public let row: PageID
  public let database: PageRecord
  /// The properties, then tags and the created and edited times. The title is the page's own.
  public let items: [Item]
  public let lookup: DatabaseLookup

  public subscript(field: FieldKey) -> Item? { items.first { $0.field.key == field } }

  /// Nil for a page that is not a row or is gone. `view` says which fields its rows show; without one every property counts as shown.
  public static func load(_ row: PageID, view: ViewID? = nil, context: DatabaseContext, in reads: IndexReads) throws(FolioError) -> RowDetail? {
    guard let page = try reads.page(row), case .database(let owner) = page.place.container, let database = try reads.page(owner) else { return nil }
    let engine = try DatabaseEngine(owner, reads: reads, context: context)
    let properties = engine.root.shape.properties
    let shown = try view.flatMap { id throws(FolioError) in try reads.view(id) }.flatMap { $0.database == owner ? $0 : nil } ?? .fallback(of: owner)
    let visible = Set(shown.fields(of: properties).filter(\.isVisible).map(\.key))
    let keys = properties.map { FieldKey.property($0.id) } + [.tags, .created, .edited]
    try engine.load(Set(keys), of: .some([row], includingTrashed: true))
    guard let position = engine.root.index[row] else { return nil }
    let cells = try reads.cells(of: row)
    var items = [Item]()
    for key in keys {
      let value = engine.values(key, of: [position])[0]
      guard case .property(let id) = key, let property = engine.root.shape[id] else {
        items.append(Item(field: DatabaseField(key, isVisible: visible.contains(key)), value: value, stored: nil, nearSide: nil))
        continue
      }
      let near = try reads.nearSide(of: property)?.id
      let field = DatabaseField(property, isVisible: visible.contains(key))
      let shape = engine.shape(of: field)
      let isStored = near == nil && !(property.type.known?.isComputed ?? false)
      items.append(
        Item(field: field.shaped(shape == .unknown ? value.shape ?? .unknown : shape), value: value, stored: isStored ? cells[id] : nil, nearSide: near))
    }
    return RowDetail(row: row, database: database, items: items, lookup: DatabaseLookup(engine))
  }
}

/// What a relation points to and which properties show it from the other side.
public struct RelationInfo: Sendable, Equatable {
  public let property: PropertyRecord
  /// Nil when the related database is gone.
  public let related: PageRecord?
  /// The property that holds the links when this one only mirrors them.
  public let nearSide: PropertyRecord?
  /// The properties of the related database that mirror this one.
  public let farSides: [PropertyRecord]

  /// Nil for a property that is gone or no relation.
  public static func load(_ property: PropertyID, in reads: IndexReads) throws(FolioError) -> RelationInfo? {
    guard let record = try reads.property(property), record.type == .relation else { return nil }
    let related = try record.config.relatedDatabase.flatMap { id throws(FolioError) in try reads.page(id) }
    return RelationInfo(property: record, related: related, nearSide: try reads.nearSide(of: record), farSides: try reads.farSides(of: record))
  }
}
