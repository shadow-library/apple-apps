import ShadowCore

public struct PropertyRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = PropertyScope

  public static let kind = FolioKind.property

  public internal(set) var id: PropertyID
  public internal(set) var database: PageID
  public var name: String
  public var type: StoredChoice<PropertyType>
  public var config: PropertyConfig
  public var rank: Rank

  public init(id: PropertyID, database: PageID, name: String, type: PropertyType, config: PropertyConfig = PropertyConfig(), rank: Rank) {
    self.id = id
    self.database = database
    self.name = name
    self.type = .known(type)
    self.config = config
    self.rank = rank
  }

  public init(id: PropertyID, reading reader: FolioMemberReader<PropertyField>) throws(FolioUnreadable) {
    self.id = id
    database = try reader.required(.database)
    name = try reader.optional(.name) ?? ""
    type = try reader.required(.type)
    config = try reader.optional(.config) ?? PropertyConfig()
    rank = try reader.required(.rank)
  }

  public var members: FolioMembers<PropertyField> {
    var members = FolioMembers<PropertyField>()
    members.put(.database, database)
    members.put(.name, name)
    members.put(.type, type)
    members.put(.config, unlessEmpty: config)
    members.put(.rank, rank)
    return members
  }
}

/// One choice of a select, multi-select or status property. Each is a record of its own, so that options added on two devices are both kept.
public struct OptionRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = OptionScope

  public static let kind = FolioKind.option

  public internal(set) var id: OptionID
  public internal(set) var property: PropertyID
  public var name: String
  var keptColor: Kept<FolioColor>
  var keptGroup: Kept<StatusGroup>
  public var rank: Rank

  /// Gray for one only a newer build knows.
  public var color: FolioColor {
    get { keptColor.value ?? .gray }
    set { keptColor.value = newValue }
  }

  /// Which part of the work a status belongs to.
  public var group: StatusGroup? {
    get { keptGroup.value }
    set { keptGroup.value = newValue }
  }

  public var hasUnknownColor: Bool { keptColor.isUnknown }
  public var hasUnknownGroup: Bool { keptGroup.isUnknown }

  /// Whether a row can be put into the group with this option. One without a group counts as to do; one of a group this build cannot read shows there, and stands for none.
  func belongs(to group: StatusGroup) -> Bool { (self.group ?? .todo) == group && !hasUnknownGroup }

  public init(id: OptionID, property: PropertyID, name: String, color: FolioColor = .gray, group: StatusGroup? = nil, rank: Rank) {
    self.id = id
    self.property = property
    self.name = name
    keptColor = Kept(color)
    keptGroup = Kept(group)
    self.rank = rank
  }

  public init(id: OptionID, reading reader: FolioMemberReader<OptionField>) throws(FolioUnreadable) {
    self.id = id
    property = try reader.required(.property)
    name = try reader.optional(.name) ?? ""
    keptColor = reader.kept(.color)
    keptGroup = reader.kept(.group)
    rank = try reader.required(.rank)
  }

  public var members: FolioMembers<OptionField> {
    var members = FolioMembers<OptionField>()
    members.put(.property, property)
    members.put(.name, name)
    members.put(.color, keptColor)
    members.put(.group, keptGroup)
    members.put(.rank, rank)
    return members
  }
}

/// A row's value for one property; nil is an emptied cell.
public struct CellRecord: KeyedFolioRecord {
  public static let kind = FolioKind.cell

  public let row: PageID
  public let property: PropertyID
  public var value: CellValue?

  public init(row: PageID, property: PropertyID, value: CellValue?) {
    self.row = row
    self.property = property
    self.value = value
  }

  public init(key: FolioKey, reading reader: FolioMemberReader<CellField>) throws(FolioUnreadable) {
    guard case .cell(let row, let property) = key else { throw .identity(key.ref) }
    self.init(row: row, property: property, value: try reader.optional(.value))
  }

  public var key: FolioKey { .cell(row: row, property) }

  public var members: FolioMembers<CellField> {
    var members = FolioMembers<CellField>()
    members.put(.value, value)
    return members
  }
}

public struct ViewRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = ViewScope

  public static let kind = FolioKind.view

  public internal(set) var id: ViewID
  public internal(set) var database: PageID
  public var name: String
  public var layout: StoredChoice<ViewLayout>
  public var filter: FilterNode?
  public var sorts: [SortRule]
  public var grouping: GroupingRule?
  public var columns: [ViewColumn]
  public var options: ViewOptions
  public var rank: Rank

  public init(
    id: ViewID, database: PageID, name: String, layout: ViewLayout, filter: FilterNode? = nil, sorts: [SortRule] = [], grouping: GroupingRule? = nil, columns: [ViewColumn] = [],
    options: ViewOptions = ViewOptions(), rank: Rank
  ) {
    self.id = id
    self.database = database
    self.name = name
    self.layout = .known(layout)
    self.filter = filter
    self.sorts = sorts
    self.grouping = grouping
    self.columns = columns
    self.options = options
    self.rank = rank
  }

  public init(id: ViewID, reading reader: FolioMemberReader<ViewField>) throws(FolioUnreadable) {
    self.id = id
    database = try reader.required(.database)
    name = try reader.optional(.name) ?? ""
    layout = try reader.required(.layout)
    filter = try reader.optional(.filter)
    sorts = try reader.optional(.sorts) ?? []
    grouping = try reader.optional(.grouping)
    columns = try reader.optional(.columns) ?? []
    options = try reader.optional(.options) ?? ViewOptions()
    rank = try reader.required(.rank)
  }

  public var members: FolioMembers<ViewField> {
    var members = FolioMembers<ViewField>()
    members.put(.database, database)
    members.put(.name, name)
    members.put(.layout, layout)
    members.put(.filter, filter)
    members.put(.sorts, sorts.isEmpty ? nil : sorts)
    members.put(.grouping, grouping)
    members.put(.columns, columns.isEmpty ? nil : columns)
    members.put(.options, unlessEmpty: options)
    members.put(.rank, rank)
    return members
  }
}
