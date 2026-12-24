import FolioCore
import Foundation

/// What the layouts do to a database beyond the model's own actions, most of it to how the view is set up.
struct LayoutActions {
  let model: DatabaseModel

  init(_ model: DatabaseModel) {
    self.model = model
  }

  // The order of rows

  /// The owner's own order shows only while the view sorts by nothing.
  var canArrange: Bool { model.view?.sorts.isEmpty == true }

  /// Whether rows can be given another group by dragging. A value that is worked out cannot be written.
  func canChangeGroup(_ snapshot: DatabaseSnapshot) -> Bool { snapshot.grouping.flatMap { snapshot.field($0.field) }?.isEditable == true }

  /// Drops rows into a group or at a spot, or does nothing where they are already.
  func drop(_ rows: [PageID], from source: RowGroup.Key?, to group: RowGroup.Key?, at spot: ListSpot<PageID>?) {
    if let group, let source, group != source {
      model.move(rows, from: source, to: group, at: canArrange ? spot : nil)
    } else if canArrange, let spot {
      model.move(rows, to: spot)
    }
  }

  /// The group that dropped rows leave. Rows chosen in several groups have to leave another one than they are dropped on, or none of them would change its group; the
  /// Mac's list drags such rows without saying at which of them the drag began.
  nonisolated static func source(of moved: [PageID], taken: RowGroup.Key?, chosen places: [RowPlace], to group: RowGroup.Key?) -> RowGroup.Key? {
    guard moved.count > 1 else { return taken }
    return places.first { moved.contains($0.row) && $0.group != group }?.group ?? taken
  }

  /// Opens a row, or adds it to the selection and takes it out again once there is one.
  func tap(_ row: PageID, extending: Bool = false) {
    if extending || !model.selection.isEmpty { toggle(row) } else { model.open(row) }
  }

  func toggle(_ row: PageID) {
    if model.selection.remove(row) == nil { model.selection.insert(row) }
  }

  /// The rows a menu or a drag that starts at a row is about: the selection when the row is in it.
  func affected(by row: PageID, _ snapshot: DatabaseSnapshot) -> [PageID] {
    guard model.selection.count > 1, model.selection.contains(row) else { return [row] }
    return snapshot.rows.map(\.id).filter(model.selection.contains)
  }

  // Filters

  enum Hiding {
    case search, filter
  }

  /// Why no row shows although the database has some.
  func hiding(_ snapshot: DatabaseSnapshot) -> Hiding? {
    guard snapshot.rows.isEmpty, snapshot.totalRows > 0 else { return nil }
    return model.query.search.allSatisfy(\.isWhitespace) ? .filter : .search
  }

  func clearSearch() { model.query.search = "" }

  func clearFilters() {
    model.query.quickFilter = nil
    guard let view = model.view, view.filter != nil else { return }
    model.configure { writes in try await writes.setFilter(nil, of: view.id) }
  }

  /// Adds a condition beside those the view has, in place of an earlier one that asks the same.
  func filter(_ condition: FilterCondition) {
    guard let view = model.view else { return }
    let filter: FilterNode
    switch view.filter {
    case nil: filter = .all([.condition(condition)])
    case .all(let nodes)?:
      let kept = nodes.filter { node in
        if case .condition(let other) = node { other.field != condition.field || other.comparison != condition.comparison } else { true }
      }
      filter = .all(kept + [.condition(condition)])
    case .some(let other): filter = .all([other, .condition(condition)])
    }
    model.configure { writes in try await writes.setFilter(filter, of: view.id) }
  }

  // Columns

  func sort(by field: FieldKey, ascending: Bool) {
    guard let view = model.view else { return }
    let rest = view.sorts.filter { $0.field != field }
    model.configure { writes in try await writes.setSorts([SortRule(field, ascending: ascending)] + rest, of: view.id) }
  }

  func removeSort(by field: FieldKey) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.setSorts(view.sorts.filter { $0.field != field }, of: view.id) }
  }

  func group(by field: FieldKey?) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.setGrouping(field.map { GroupingRule($0) }, of: view.id) }
  }

  func hide(_ field: FieldKey) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.setColumns([field], visible: false, of: view.id) }
  }

  func setWidth(_ width: Int?, of field: FieldKey) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.setWidth(width, of: field, in: view.id) }
  }

  func moveColumn(_ field: FieldKey, to spot: ListSpot<FieldKey>) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.moveColumn(field, to: spot, in: view.id) }
  }

  func calculate(_ function: RollupFunction?, of field: FieldKey) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.setCalculation(function, of: field, in: view.id) }
  }

  func editOptions(_ change: @escaping @Sendable (inout ViewOptions) -> Void) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.editOptions(of: view.id, change) }
  }

  func setGroups(_ groups: [RowGroup.Key], hidden: Bool) {
    guard let view = model.view else { return }
    model.configure { writes in try await writes.setGroups(groups, hidden: hidden, of: view.id) }
  }

  enum Side {
    case before, after
  }

  /// Adds a text property beside a column, whose type its editor changes. `done` gets it once it is stored.
  func insertProperty(_ side: Side, _ field: FieldKey?, done: @escaping @MainActor (PropertyID) -> Void) {
    guard let view = model.view else { return }
    let database = model.database
    model.configure { writes in
      let draft = PropertyDraft(String(localized: "Property", table: "DatabaseLayouts"), .text)
      let spot: ListSpot<PropertyID> =
        switch (field, side) {
        case (.property(let id)?, .before): .before(id)
        case (.property(let id)?, .after): .after(id)
        case (.title?, .after): .first
        default: .last
        }
      let property = try await writes.addProperty(draft, to: database, at: spot, in: view.id)
      if let field {
        // The order of the view's columns is its own, so the new one is put beside the column it was asked for.
        try await writes.moveColumn(.property(property), to: side == .before ? .before(field) : .after(field), in: view.id)
      }
      done(property)
    }
  }

  // Groups of a board

  /// The choice a column stands for. Only choices have an order that the owner makes.
  func option(of group: RowGroup.Key) -> OptionID? { if case .option(let id) = group { id } else { nil } }

  func moveOption(_ option: OptionID, to spot: ListSpot<OptionID>) { model.configure { writes in try await writes.moveOption(option, to: spot) } }

  // Dates

  /// Whether dates can be changed here. A created time or a formula places rows but cannot be moved.
  static func canChangeDates(_ snapshot: DatabaseSnapshot) -> Bool { snapshot.field(snapshot.dateField)?.isEditable == true }

  /// A row that starts on a day, in the property the view places rows by.
  func addRow(on day: CivilDate, in group: RowGroup.Key? = nil, _ snapshot: DatabaseSnapshot) {
    guard case .property(let property) = snapshot.dateField, Self.canChangeDates(snapshot) else { return model.addRow(in: group) }
    model.addRow(in: group, cells: [property: .date(DateValue(day))])
  }

  /// Gives rows a new first day, all in one step for Undo. Each keeps its times and its length.
  func move(_ moves: [RowMove], _ snapshot: DatabaseSnapshot) {
    let (field, end) = (snapshot.dateField, snapshot.endField)
    changeDates(moves) { writes, move in try await writes.moveRow(move.row, to: move.day, of: field, endField: end) }
  }

  func setDays(_ days: [(row: PageID, days: ClosedRange<CivilDate>)], _ snapshot: DatabaseSnapshot) {
    let (field, end) = (snapshot.dateField, snapshot.endField)
    changeDates(days) { writes, change in try await writes.setDays(change.days, of: field, endField: end, in: change.row) }
  }

  private func changeDates<Change>(_ changes: [Change], _ write: @escaping @MainActor (DatabaseWrites, Change) async throws -> RowPatch) {
    guard !changes.isEmpty else { return }
    let rows = model.changes
    model.window.perform(DatabaseErrors.headline) {
      var patch = RowPatch()
      // A row that is locked stops the rest, and what was moved before it can still be taken back.
      defer { rows.register(patch, named: LocalizedStringResource("Change Dates", table: "DatabaseLayouts")) }
      for change in changes { patch = patch + (try await write(rows.writes, change)) }
    }
  }

  /// Takes the days off a row, which then waits among those without a date.
  func removeDates(of rows: [PageID], _ snapshot: DatabaseSnapshot) { model.set(nil, of: snapshot.dateField, in: rows) }
}
