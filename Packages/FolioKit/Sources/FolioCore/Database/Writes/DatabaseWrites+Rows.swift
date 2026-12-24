import ShadowCore
import ShadowStore

extension DatabaseWrites {
  /// Adds a row that shows where it was added: it starts with what the group and the view's filter ask for, and a status with its first option. `cells` go before
  /// those.
  @discardableResult
  public func addRow(
    to database: PageID, title: String = "", in view: ViewID? = nil, group: RowGroup.Key? = nil, at spot: ListSpot<PageID> = .last, cells: [PropertyID: CellValue] = [:]
  ) async throws(FolioError) -> PageID {
    try await editRows { writer, transaction in
      let editing = writer.editing
      _ = try editing.database(database)
      let shape = try writer.shape(of: database)
      let presets = try RowPresets(
        try view.flatMap { try editing.reads.view($0) }, group: group, title: title, given: cells, shape: shape, moment: editing.moment, in: editing.reads)
      let plan = RankPlan(inserting: 1, spot, in: try editing.ranks(ofRowsIn: database))
      for (id, rank) in plan.shifted { try writer.setRank(rank, of: id, &transaction) }
      let row = try writer.addRow(title, at: plan.inserted[0], to: database, &transaction)
      try writer.apply(presets, to: row, &transaction)
      return row
    }.value
  }

  /// Fills a row that was made another way, as from a template, with what the group and the view's filter ask for, where its cells are still empty.
  @discardableResult
  public func fillRow(_ row: PageID, for view: ViewID?, group: RowGroup.Key? = nil) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      let editing = writer.editing
      let (page, shape) = try writer.row(row, transaction)
      let presets = try RowPresets(
        try view.flatMap { try editing.reads.view($0) }, group: group, title: page.title, given: try editing.reads.cells(of: row), shape: shape, moment: editing.moment,
        in: editing.reads)
      try writer.apply(presets, to: row, &transaction)
    }.patch
  }

  /// Moves rows in the owner's own order, which shows where a view does not sort. They gather at the spot in the order given.
  @discardableResult
  public func moveRows(_ rows: [PageID], to spot: ListSpot<PageID>, in database: PageID) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in try writer.move(rows, to: spot, in: database, &transaction) }.patch
  }

  /// Moves rows to another group of a view by giving them its value, and to a spot in the owner's order when one is named. `source` is the group they were taken
  /// from, which a row that is in several leaves. A date keeps its time, its length and its place in the week, month or year.
  @discardableResult
  public func moveRows(
    _ rows: [PageID], from source: RowGroup.Key?, to group: RowGroup.Key, in view: ViewID, at spot: ListSpot<PageID>? = nil
  ) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      let (record, _) = try writer.editing.view(view, transaction)
      if source != group, let rule = record.grouping(in: try writer.shape(of: record.database)) {
        for row in rows { try writer.place(row, in: group, from: source, rule.field, &transaction) }
      }
      if let spot { try writer.move(rows, to: spot, in: record.database, &transaction) }
    }.patch
  }

  /// Puts rows in the trash; `undo` or `restoreRows` brings them back with everything in them.
  @discardableResult
  public func trashRows(_ rows: [PageID]) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in for row in rows { try writer.trash(row, at: writer.editing.moment.millis, &transaction) } }.patch
  }

  @discardableResult
  public func restoreRows(_ rows: [PageID]) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in for row in rows { try writer.trash(row, at: nil, &transaction) } }.patch
  }

  /// Moves a row to another first day, as a drag on a calendar or a timeline does; its times and length stay. `endField` is the view's, when it has one.
  @discardableResult
  public func moveRow(_ row: PageID, to day: CivilDate, of field: FieldKey, endField: FieldKey? = nil) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      let start = try writer.date(of: field, in: row, transaction)
      try writer.set(.date(start?.moved(to: day) ?? DateValue(day)), of: field, in: row, &transaction)
      guard let start, let endField, endField != field, let end = try writer.date(of: endField, in: row, transaction) else { return }
      try writer.set(.date(end.moved(to: end.start.adding(days: day.dayNumber - start.start.dayNumber))), of: endField, in: row, &transaction)
    }.patch
  }

  /// Gives a row its first and last day, as pulling the ends of a bar does; its times stay.
  @discardableResult
  public func setDays(_ days: ClosedRange<CivilDate>, of field: FieldKey, endField: FieldKey? = nil, in row: PageID) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      let start = try writer.date(of: field, in: row, transaction)
      if let endField, endField != field {
        let end = try writer.date(of: endField, in: row, transaction)
        try writer.set(.date(DateValue(days.lowerBound, minute: start?.startMinute)), of: field, in: row, &transaction)
        try writer.set(.date(DateValue(days.upperBound, minute: end?.startMinute)), of: endField, in: row, &transaction)
      } else {
        let date = DateValue(days.lowerBound, minute: start?.startMinute, end: days.upperBound, endMinute: start?.endMinute)
        try writer.set(.date(date), of: field, in: row, &transaction)
      }
    }.patch
  }
}

extension CellWriter {
  /// The date a field shows, whatever type it is stored in.
  mutating func date(of field: FieldKey, in row: PageID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> DateValue? {
    guard case .property(let id) = field else { throw .computedField(field) }
    let shape = try self.row(row, transaction).shape
    let cell = try stored(id, in: row, transaction)
    guard case .date(let date) = CellConversion.value(of: cell, as: .date, options: shape.options(of: id)) else { return nil }
    return date
  }

  /// Gives a row the value of a group.
  mutating func place(_ row: PageID, in group: RowGroup.Key, from source: RowGroup.Key?, _ field: FieldKey, _ transaction: inout WriteTransaction) throws(FolioError) {
    switch field {
    case .title, .created, .edited, .unknown: throw .computedField(field)
    case .tags:
      if case .tag(let old)? = source { try setTag(old, false, on: row, &transaction) }
      if case .tag(let new) = group { try setTag(new, true, on: row, &transaction) }
    case .property(let id):
      let shape = try self.row(row, transaction).shape
      let property = try self.property(id, in: shape)
      guard property.type.known?.isComputed != true else { throw .computedField(field) }
      let isRelation = property.type == .relation
      let current = isRelation ? .relation(try links(of: property, in: row, transaction)) : try stored(id, in: row, transaction)
      let options = shape.options(of: id)
      try set(try GroupValue.cell(group, of: property, options: options, from: source, current: current, today: editing.moment.today), of: field, in: row, &transaction)
    }
  }
}
