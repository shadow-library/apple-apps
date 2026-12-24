import GRDB
import ShadowCore
import ShadowStore

extension DatabaseEditing {
  /// A view and its database's properties. A database without views shows one that is not stored; changing that one stores it.
  func view(_ id: ViewID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> (view: ViewRecord, properties: [PropertyRecord]) {
    if let view = try ViewRecord.read(id, in: transaction).live { return (view, try reads.properties(of: view.database)) }
    let databases = try reads.fetch(PageRecord.self, "WHERE json_extract(members, '$.variant') = ?", [PageVariant.database.rawValue])
    guard let database = databases.first(where: { ViewRecord.fallback(of: $0.id).id == id }), try reads.views(of: database.id).isEmpty else { throw .absent(id.ref) }
    return (.fallback(of: database.id), try reads.properties(of: database.id))
  }

  func change(
    _ id: ViewID, _ transaction: inout WriteTransaction, _ change: (inout ViewRecord, [PropertyRecord]) throws(FolioError) -> Void
  ) throws(FolioError) {
    var (view, properties) = try view(id, transaction)
    try requireUnlocked(view.database)
    try change(&view, properties)
    try view.put(in: &transaction)
  }

  func addView(_ view: ViewRecord, at spot: ListSpot<ViewID>, _ transaction: inout WriteTransaction) throws(FolioError) -> ViewID {
    var view = view
    let views = try reads.views(of: view.database)
    let plan = RankPlan(inserting: 1, spot, in: views.map { ($0.id, $0.rank) })
    view.rank = plan.inserted[0]
    try view.create(in: &transaction)
    for (id, rank) in plan.shifted { try ViewRecord.edit(id, in: &transaction) { $0.rank = rank } }
    return view.id
  }
}

extension DatabaseWrites {
  func changeView(_ id: ViewID, _ change: @Sendable (inout ViewRecord, [PropertyRecord]) throws(FolioError) -> Void) async throws(FolioError) {
    try await edit { editing, transaction in try editing.change(id, &transaction, change) }
  }

  /// Adds a view that shows the database well from the start: a board grouped by a status or select, a calendar and a timeline by the first date, cards with the first
  /// few properties. An app names a view without a name after its layout.
  @discardableResult
  public func addView(_ name: String = "", _ layout: ViewLayout, to database: PageID, at spot: ListSpot<ViewID> = .last) async throws(FolioError) -> ViewID {
    try await edit { editing, transaction in
      try editing.requireUnlocked(database)
      var view = ViewRecord(id: editing.moment.newID(), database: database, name: OptionList.clean(name), layout: layout, rank: .first)
      ViewDefaults.complete(&view, from: nil, try editing.reads.properties(of: database))
      return try editing.addView(view, at: spot, &transaction)
    }
  }

  /// An empty name is allowed, and two views can share one.
  public func renameView(_ id: ViewID, to name: String) async throws(FolioError) { try await changeView(id) { view, _ in view.name = OptionList.clean(name) } }

  /// A copy with every setting, right after the original. Without a name it has the original's with a number.
  @discardableResult
  public func duplicateView(_ id: ViewID, named name: String? = nil) async throws(FolioError) -> ViewID {
    try await edit { editing, transaction in
      let (view, _) = try editing.view(id, transaction)
      try editing.requireUnlocked(view.database)
      let names = try editing.reads.views(of: view.database).map(\.name)
      var copy = ViewRecord(
        id: editing.moment.newID(), database: view.database, name: name.map(OptionList.clean) ?? (view.name.isEmpty ? "" : DatabaseNames.free(view.name, among: names)),
        layout: .table, filter: view.filter, sorts: view.sorts, grouping: view.grouping, columns: view.columns, options: view.options, rank: .first)
      copy.layout = view.layout
      return try editing.addView(copy, at: .after(id), &transaction)
    }
  }

  /// Refuses the only view of a database.
  public func deleteView(_ id: ViewID) async throws(FolioError) {
    try await edit { editing, transaction in
      let (view, _) = try editing.view(id, transaction)
      try editing.requireUnlocked(view.database)
      guard try editing.reads.views(of: view.database).contains(where: { $0.id != id }) else { throw FolioError(.databaseLastView, "A database keeps one view.") }
      try ViewRecord.remove(id, in: &transaction)
    }
  }

  public func restoreView(_ id: ViewID) async throws(FolioError) {
    try await edit { editing, transaction in
      try editing.requireUnlocked(try ViewRecord.present(id.ref, in: transaction).record.database)
      try ViewRecord.restore(id, in: &transaction)
    }
  }

  public func moveView(_ id: ViewID, to spot: ListSpot<ViewID>) async throws(FolioError) {
    try await edit { editing, transaction in
      let (view, _) = try editing.view(id, transaction)
      try editing.requireUnlocked(view.database)
      let views = try editing.reads.views(of: view.database)
      for (id, rank) in RankPlan.moving([id], to: spot, in: views.map { ($0.id, $0.rank) }) { try ViewRecord.edit(id, in: &transaction) { $0.rank = rank } }
    }
  }

  /// Keeps the filter, sorts and everything else a view says; a layout that needs a date or something to group by gets one when the view names none.
  public func setLayout(_ layout: ViewLayout, of id: ViewID) async throws(FolioError) {
    try await changeView(id) { view, properties in
      guard view.layout != layout else { return }
      let before = view.layout.known
      view.layout = .known(layout)
      ViewDefaults.complete(&view, from: before ?? .table, properties)
    }
  }

  /// Nil, like a group without conditions, shows every row.
  public func setFilter(_ filter: FilterNode?, of id: ViewID) async throws(FolioError) {
    if let filter, filter.depth > FilterNode.maximumDepth { throw FolioError(.databaseFilterTooDeep, "A filter nests at most \(FilterNode.maximumDepth) levels.") }
    try await changeView(id) { view, _ in view.filter = filter?.conditions.isEmpty == true ? nil : filter }
  }

  /// The first rule decides, the next ones among rows it finds equal. A field counts once.
  public func setSorts(_ sorts: [SortRule], of id: ViewID) async throws(FolioError) {
    var seen = Set<FieldKey>()
    let sorts = sorts.filter { seen.insert($0.field).inserted }
    try await changeView(id) { view, _ in view.sorts = sorts }
  }

  /// Refuses the title and files, whose groups no row could be put into.
  public func setGrouping(_ grouping: GroupingRule?, of id: ViewID) async throws(FolioError) {
    try await changeView(id) { view, properties throws(FolioError) in
      if let field = grouping?.field, field != view.grouping?.field, field == .title || properties.contains(where: { .property($0.id) == field && $0.type == .files }) {
        throw FolioError(.databaseInvalidValue, "Rows are not grouped by \(field.text).")
      }
      view.grouping = grouping
    }
  }

  /// Folds groups or takes them off the board, or brings them back.
  public func setGroups(_ groups: [RowGroup.Key], hidden: Bool, of id: ViewID) async throws(FolioError) {
    try await changeView(id) { view, properties in
      guard var rule = view.grouping(in: DatabaseShape(id: view.database, properties: properties, options: [:])) else { return }
      let names = groups.map(\.text)
      rule.hidden = hidden ? CellRules.unique(rule.hidden + names) : rule.hidden.filter { !names.contains($0) }
      view.grouping = rule
    }
  }

  /// The title is always shown.
  public func setColumns(_ fields: [FieldKey], visible: Bool, of id: ViewID) async throws(FolioError) {
    let fields = Set(fields.filter { $0 != .title })
    try await changeView(id) { view, properties in
      view.columns = view.columns(listing: fields, properties).map { column in
        var column = column
        if fields.contains(column.field) { column.isVisible = visible }
        return column
      }
    }
  }

  /// In points at the standard text size, kept within `ViewDefaults.widths`; nil goes back to the width of the type.
  public func setWidth(_ width: Int?, of field: FieldKey, in id: ViewID) async throws(FolioError) {
    let width = width.map { min(max($0, ViewDefaults.widths.lowerBound), ViewDefaults.widths.upperBound) }
    try await changeView(id) { view, properties in
      view.columns = view.columns(listing: [field], properties).map { column in
        var column = column
        if column.field == field { column.width = width }
        return column
      }
    }
  }

  public func moveColumn(_ field: FieldKey, to spot: ListSpot<FieldKey>, in id: ViewID) async throws(FolioError) {
    guard spot != .before(field), spot != .after(field) else { return }
    try await changeView(id) { view, properties in
      let all = Set(properties.map { FieldKey.property($0.id) })
      var wanted: Set<FieldKey> = [field]
      switch spot {
      case .first: break
      case .last: wanted.formUnion(all)
      case .before(let other), .after(let other): wanted.insert(other)
      }
      var columns = view.columns(listing: wanted, properties)
      guard let from = columns.firstIndex(where: { $0.field == field }) else { return }
      let column = columns.remove(at: from)
      columns.insert(column, at: spot.index(in: columns.map(\.field)))
      view.columns = columns
    }
  }

  /// Card size, preview, date fields, scale and the like.
  public func editOptions(of id: ViewID, _ change: @Sendable (inout ViewOptions) -> Void) async throws(FolioError) {
    try await changeView(id) { view, _ in change(&view.options) }
  }

  public func setCalculation(_ function: RollupFunction?, of field: FieldKey, in id: ViewID) async throws(FolioError) {
    try await editOptions(of: id) { $0.calculations[field] = function }
  }
}

extension FilterNode {
  /// How many levels it nests, a condition alone being one.
  public var depth: Int {
    switch self {
    case .condition: 1
    case .all(let nodes), .any(let nodes): 1 + (nodes.map(\.depth).max() ?? 0)
    }
  }
}
