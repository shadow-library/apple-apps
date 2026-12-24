import ShadowCore

/// What a view shows before the owner decides.
public enum ViewDefaults {
  public static let widths = 40...1200
  /// How many properties a card or a list line starts with.
  private static let cardProperties = 3

  /// In points at the standard text size.
  public static func width(of form: DatabaseField.Form) -> Int {
    switch form {
    case .title: 280
    case .tags: 180
    case .unsupported: 140
    case .type(let type):
      switch type {
      case .text, .url, .email, .relation, .multiSelect: 200
      case .number, .checkbox: 110
      case .select, .status, .phone, .rollup, .formula: 150
      case .date, .files, .createdTime, .editedTime: 170
      }
    }
  }

  /// A table lists nothing and so shows every property, new ones included; a card shows the first few that say something at a glance; a calendar and a timeline, whose
  /// bars hold one line, only the title.
  static func columns(for layout: ViewLayout, _ properties: [PropertyRecord], groupedBy group: FieldKey? = nil) -> [ViewColumn] {
    let shown: Int
    switch layout {
    case .table: return []
    case .board, .list, .gallery: shown = cardProperties
    case .calendar, .timeline: shown = 0
    }
    let glanceable = properties.filter { property in
      guard let type = property.type.known, FieldKey.property(property.id) != group else { return false }
      return type != .files && type != .createdTime && type != .editedTime
    }
    return [ViewColumn(.title)] + glanceable.prefix(shown).map { ViewColumn(.property($0.id)) }
  }

  /// A status first, then a select, a multi-select, a check box.
  static func grouping(_ properties: [PropertyRecord]) -> GroupingRule? {
    let types: [PropertyType] = [.status, .select, .multiSelect, .checkbox, .relation]
    for type in types { if let property = properties.first(where: { $0.type == type }) { return GroupingRule(.property(property.id)) } }
    return nil
  }

  static func dateField(_ properties: [PropertyRecord]) -> FieldKey { properties.first { $0.type == .date }.map { .property($0.id) } ?? .created }

  /// Gives a view what its layout cannot do without, and leaves what it has. `layout` is the one it changes from, nil for a new view.
  static func complete(_ view: inout ViewRecord, from layout: ViewLayout?, _ properties: [PropertyRecord]) {
    guard let current = view.layout.known else { return }
    let ids = Set(properties.map(\.id))
    func exists(_ field: FieldKey) -> Bool { if case .property(let id) = field { ids.contains(id) } else { true } }
    if current == .board, view.grouping.map({ !exists($0.field) }) ?? true { view.grouping = grouping(properties) }
    if current == .calendar || current == .timeline, view.options.dateField.map({ !exists($0) }) ?? true { view.options.dateField = dateField(properties) }
    if view.columns.isEmpty, layout == nil || layout == .table { view.columns = columns(for: current, properties, groupedBy: view.grouping?.field) }
  }
}

extension ViewOptions {
  /// Whether a status is grouped by the part of the work it belongs to rather than by each option.
  public var groupsByStatus: Bool {
    get { flag("status_groups") }
    set { setFlag("status_groups", newValue) }
  }

  /// Whether a card shows its whole picture rather than as much of it as fills the card's width.
  public var fitsPictures: Bool {
    get { flag("fit") }
    set { setFlag("fit", newValue) }
  }

  /// Whether rows of a timeline that do not meet share a line.
  public var sharesLanes: Bool {
    get { flag("shared_lanes") }
    set { setFlag("shared_lanes", newValue) }
  }

  /// Nil shows the layout's own.
  public var icon: PageIcon? {
    get { value("icon") }
    set { set("icon", newValue) }
  }
}

/// What a view can say in a way that only a newer build knows.
public enum ViewPart: CaseIterable, Hashable, Sendable {
  case filter
  case sorts
  case grouping
  case columns
  /// Where a calendar or a timeline puts a row.
  case dates
  case calculations
  /// Its icon, the size and the picture of its cards, or the scale of a timeline.
  case appearance
}

extension ViewRecord {
  /// The parts that hold something this build does not know. It is left out of what the view shows, and stays in the view however the rest is changed.
  public var unknownParts: Set<ViewPart> {
    Set(
      ViewPart.allCases.filter { part in
        switch part {
        case .filter: filter?.holdsUnknown == true
        case .sorts: sorts.contains(where: \.field.isUnknown)
        case .grouping: grouping.map { $0.field.isUnknown || $0.unread("by") != nil } ?? false
        case .columns: columns.contains(where: \.field.isUnknown)
        case .dates: [options.dateField, options.endField].contains { $0?.isUnknown == true }
        case .calculations: options.holdsUnknownCalculations
        case .appearance: options.holdsUnknownAppearance
        }
      })
  }

  /// Stands in for the views of a database that has none, which two devices deleting one each can leave. Saving it makes it real, under the same id everywhere.
  static func fallback(of database: PageID) -> ViewRecord {
    ViewRecord(id: ViewID(derivedID("\(FolioCore.identifier).default-view", database.text)), database: database, name: "", layout: .table, rank: .first)
  }

  /// The columns written out as far as the wanted fields, so that one can move among them. What follows stays unlisted, and columns of deleted properties keep their
  /// places in case those come back.
  func columns(listing wanted: Set<FieldKey>, _ properties: [PropertyRecord]) -> [ViewColumn] {
    var seen = Set<FieldKey>()
    var listed = columns.filter { seen.insert($0.field).inserted }
    if seen.insert(.title).inserted { listed.insert(ViewColumn(.title), at: 0) }
    let isTable = (layout.known ?? .table) == .table
    let rest = properties.map { ViewColumn(.property($0.id), visible: isTable) } + [FieldKey.tags, .created, .edited].map { ViewColumn($0, visible: false) }
    let unlisted = rest.filter { !seen.contains($0.field) }
    guard let last = unlisted.lastIndex(where: { wanted.contains($0.field) }) else { return listed }
    return listed + unlisted[...last]
  }

  /// Every field in the view's order. The title is always shown; a property the view does not list comes last, shown in a table and hidden elsewhere.
  func fields(of properties: [PropertyRecord]) -> [DatabaseField] {
    let byID = Dictionary(uniqueKeysWithValues: properties.map { ($0.id, $0) })
    var seen = Set<FieldKey>()
    var fields = [DatabaseField]()
    func add(_ key: FieldKey, visible: Bool, width: Int?) {
      guard seen.insert(key).inserted else { return }
      let width = width.map { min(max($0, ViewDefaults.widths.lowerBound), ViewDefaults.widths.upperBound) }
      switch key {
      case .property(let id): if let property = byID[id] { fields.append(DatabaseField(property, isVisible: visible, width: width)) }
      case .title, .created, .edited, .tags: fields.append(DatabaseField(key, isVisible: visible || key == .title, width: width))
      case .unknown: break
      }
    }
    if !columns.contains(where: { $0.field == .title }) { add(.title, visible: true, width: nil) }
    for column in columns { add(column.field, visible: column.isVisible, width: column.width) }
    for property in properties { add(.property(property.id), visible: (layout.known ?? .table) == .table, width: nil) }
    for key in [FieldKey.tags, .created, .edited] { add(key, visible: false, width: nil) }
    return fields
  }
}
