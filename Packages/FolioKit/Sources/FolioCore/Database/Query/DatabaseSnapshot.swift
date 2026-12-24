import Foundation
import ShadowCore

/// A row as a view shows it. It holds the values of the fields the view shows or works with; any other field reads as empty.
public struct DatabaseRow: Sendable, Equatable, Identifiable {
  public let id: PageID
  public let title: String
  public let icon: PageIcon?
  public let cover: PageCover?
  /// In milliseconds since 1970, as is `editedAt`.
  public let createdAt: Int64
  public let editedAt: Int64
  private let slots: [FieldKey: Int]
  private let cells: [ComputedValue]

  init(_ row: SheetRow, slots: [FieldKey: Int], cells: [ComputedValue]) {
    id = row.id
    title = row.title
    icon = row.icon
    cover = row.cover
    createdAt = row.createdAt
    editedAt = row.editedAt
    self.slots = slots
    self.cells = cells
  }

  public subscript(field: FieldKey) -> ComputedValue { slots[field].map { cells[$0] } ?? .empty }

  /// Whether the field's value was loaded, and an empty one is not just unknown here.
  public func holds(_ field: FieldKey) -> Bool { slots[field] != nil }

  public var values: [FieldKey: ComputedValue] { slots.mapValues { cells[$0] } }
}

/// One view of a database: its rows filtered, sorted and grouped, with the values they show.
///
/// Observe it with `workspace.observe(DatabaseContext.kinds) { try DatabaseSnapshot.load(database, view: view, context: context, in: $0) }`.
public struct DatabaseSnapshot: Sendable, Equatable {
  public let page: PageRecord
  /// Every view in order; empty when the last ones were deleted on two devices, and `view` then stands in.
  public let views: [ViewRecord]
  public let view: ViewRecord
  /// All fields, in the view's order.
  public let fields: [DatabaseField]
  public let lookup: DatabaseLookup
  /// The rows that pass the filter, in the view's order.
  public private(set) var rows: [DatabaseRow]
  /// How many rows `showing(first:)` left out of `rows`.
  public private(set) var omittedRows = 0
  /// What the rows are grouped by: the view's own rule, or a board's default when that names nothing any more. Nil when `groups` is empty.
  public let grouping: GroupingRule?
  /// Hidden groups included, each with its rows.
  public let groups: [RowGroup]
  /// The foot of each column over all of `rows`.
  public let calculations: [FieldKey: ComputedValue]
  /// The field a calendar or a timeline places rows by: the view's own, or the database's first date when that names nothing any more.
  public let dateField: FieldKey
  /// How many rows the database has, those the filter hides included.
  public let totalRows: Int

  public var database: PageID { page.id }
  /// A layout of a newer build is shown as a table.
  public var layout: ViewLayout { view.layout.known ?? .table }
  public var columns: [DatabaseField] { fields.filter(\.isVisible) }
  public func field(_ key: FieldKey) -> DatabaseField? { fields.first { $0.key == key } }

  /// The same view with only its first rows, for a place that has little room. What the feet of the columns say is still about all of them. A grouped view stays
  /// whole, since the size of a group is read from its rows.
  public func showing(first count: Int) -> DatabaseSnapshot {
    guard groups.isEmpty, rows.count > count else { return self }
    var part = self
    part.omittedRows = rows.count - max(count, 0)
    part.rows = Array(rows.prefix(max(count, 0)))
    return part
  }

  /// Nil when the database is gone. A view that is gone gives way to the first one. `search` keeps the rows that hold each of its words in a field the view shows.
  /// `more` names fields whose values are wanted although the view does not show them.
  public static func load(
    _ database: PageID, view: ViewID? = nil, search: String = "", more: Set<FieldKey> = [], context: DatabaseContext, in reads: IndexReads
  ) throws(FolioError) -> DatabaseSnapshot? {
    guard let page = try reads.page(database), page.variant == .database else { return nil }
    let views = try reads.views(of: database)
    let shown = views.first { $0.id == view } ?? views.first ?? .fallback(of: database)
    return try load(page, as: shown, views: views, search: search, more: more, context: context, in: reads)
  }

  /// Shows a view as given, saved or not, as while its settings are being tried out.
  public static func load(
    _ database: PageID, as view: ViewRecord, search: String = "", more: Set<FieldKey> = [], context: DatabaseContext, in reads: IndexReads
  ) throws(FolioError) -> DatabaseSnapshot? {
    guard let page = try reads.page(database), page.variant == .database else { return nil }
    return try load(page, as: view, views: try reads.views(of: database), search: search, more: more, context: context, in: reads)
  }

  private static func load(
    _ page: PageRecord, as view: ViewRecord, views: [ViewRecord], search: String, more: Set<FieldKey>, context: DatabaseContext, in reads: IndexReads
  ) throws(FolioError) -> DatabaseSnapshot {
    let engine = try DatabaseEngine(page.id, reads: reads, context: context)
    let shape = engine.root.shape
    var fields = view.fields(of: shape.properties)
    let existing = Set(fields.map(\.key))
    let layout = view.layout.known ?? .table
    let sorts = view.sorts.filter { existing.contains($0.field) }
    let calculations = view.options.calculations.filter { existing.contains($0.key) }
    let rule = view.grouping(in: shape)
    let conditions = view.filter?.conditions.filter { existing.contains($0.field) } ?? []

    let dateField = view.options.dateField.flatMap { existing.contains($0) ? $0 : nil } ?? ViewDefaults.dateField(shape.properties)

    var shown = fields.filter(\.isVisible).map(\.key) + calculations.keys + more
    if layout == .calendar || layout == .timeline { shown += [dateField, view.options.endField].compactMap(\.self) }
    if case .files(let property) = view.options.preview { shown.append(.property(property)) }
    if let rule { shown.append(rule.field) }
    shown = shown.filter(existing.contains)

    let named = conditions.reduce(into: Set<PageID>()) { pages, condition in if case .pages(let ids) = condition.operand { pages.formUnion(ids) } }
    try engine.load(Set(shown + conditions.map(\.field) + sorts.map(\.field)), of: .all, naming: named)

    let shapes = Dictionary(uniqueKeysWithValues: fields.map { ($0.key, engine.shape(of: $0)) })
    let filter = PreparedFilter(view.filter, context: context, names: engine.names) { shapes[$0] }
    var rows = Array(engine.root.rows.indices)
    if !filter.fields.isEmpty {
      let values = Dictionary(uniqueKeysWithValues: filter.fields.map { ($0, engine.values($0, of: rows)) })
      rows = rows.filter { row in filter.passes { values[$0]?[row] ?? .empty } }
    }
    let terms = search.split(whereSeparator: \.isWhitespace).map { TextFolding.searchable(String($0)) }
    if !terms.isEmpty {
      let columns = fields.filter(\.isVisible).map { engine.values($0.key, of: rows) }
      rows = rows.enumerated().filter { position, _ in
        let words = columns.flatMap { engine.names.words(of: $0[position]) }.map(TextFolding.searchable)
        return terms.allSatisfy { term in words.contains { $0.range(of: term) != nil } }
      }.map(\.element)
    }
    let order = ValueOrder(names: engine.names, locale: context.locale)
    rows = order.sorted(rows, by: sorts.map { (engine.values($0.field, of: rows), $0.isAscending) })

    var slots = [FieldKey: Int]()
    var columns = [[ComputedValue]]()
    for field in shown where slots[field] == nil {
      slots[field] = columns.count
      columns.append(engine.values(field, of: rows))
    }
    let built = rows.enumerated().map { position, row in DatabaseRow(engine.root.rows[row], slots: slots, cells: columns.map { $0[position] }) }
    for index in fields.indices where fields[index].shape == .unknown {
      let found = slots[fields[index].key].flatMap { columns[$0].lazy.compactMap(\.shape).first }
      fields[index] = fields[index].shaped(found ?? shapes[fields[index].key] ?? .unknown)
    }

    func work(over positions: some Collection<Int>) -> [FieldKey: ComputedValue] {
      Dictionary(
        uniqueKeysWithValues: calculations.compactMap { field, function in
          slots[field].map { slot in (field, function.result(over: positions.map { columns[slot][$0] })) }
        })
    }
    var groups = [RowGroup]()
    if let rule, let slot = slots[rule.field] {
      let property: PropertyRecord? = if case .property(let id) = rule.field { shape[id] } else { nil }
      let type = property?.type.known
      let grouping = RowGrouping(
        rule: rule, options: type?.hasOptions == true ? property.map { shape.options(of: $0.id).records } ?? [] : [], type: type,
        groupsByStatus: view.options.groupsByStatus, order: order, firstWeekday: context.firstWeekday)
      let hidden = Set(rule.hidden)
      groups = grouping.groups(of: Array(built.indices), values: columns[slot]).map { key, positions in
        RowGroup(key: key, rows: positions.map { built[$0] }, calculations: work(over: positions), isHidden: hidden.contains(key.text))
      }
    }
    return DatabaseSnapshot(
      page: page, views: views, view: view, fields: fields, lookup: DatabaseLookup(engine), rows: built, grouping: rule, groups: groups,
      calculations: work(over: built.indices), dateField: dateField, totalRows: engine.root.rows.count)
  }
}

extension DatabaseEngine {
  /// The shape of a field's values where the properties alone tell it.
  func shape(of field: DatabaseField) -> ValueShape {
    guard case .property(let id) = field.key, let property = root.shape[id], property.type == .rollup else { return field.shape }
    let config = property.config
    guard !config.holdsUnknownRollup else { return .unknown }
    var over = config.rollupField == nil ? ValueShape.text : .unknown
    if case .property(let target)? = config.rollupField {
      let related = config.rollupRelation.flatMap { root.shape[$0]?.config.relatedDatabase }.flatMap { database in sheets.first { $0.shape.id == database } }
      over = related?.shape[target]?.type.known?.shape ?? .unknown
    } else if config.rollupField == .created || config.rollupField == .edited {
      over = .date
    }
    return config.rollupFunction.shape(over: over)
  }
}

extension DatabaseField {
  func shaped(_ shape: ValueShape) -> DatabaseField {
    DatabaseField(key, name: name, form: form, config: config, shape: shape, isVisible: isVisible, width: width)
  }
}
