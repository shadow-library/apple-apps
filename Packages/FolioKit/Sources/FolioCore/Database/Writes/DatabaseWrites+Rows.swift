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

  /// Moves a row past its neighbors in the owner's own order, `siblings` being the rows it is shown among. The step counts from where the row stands when it is
  /// written, so that steps asked for in quick succession add up. It stops at either end.
  @discardableResult
  public func moveRow(_ row: PageID, by step: Int, among siblings: [PageID], in database: PageID) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      let shown = Set(siblings)
      let order = try writer.editing.ranks(ofRowsIn: database).map(\.id).filter { shown.contains($0) }
      guard let index = order.firstIndex(of: row) else { return }
      let target = min(max(index + step, 0), order.count - 1)
      guard target != index else { return }
      try writer.move([row], to: target < index ? .before(order[target]) : .after(order[target]), in: database, &transaction)
    }.patch
  }

  /// Moves rows to another group of a view by giving them its value, and to a spot in the owner's order when one is named. `source` is the group they were taken
  /// from, which a row that is in several leaves. A date keeps its time, its length and its place in the week, month or year.
  @discardableResult
  public func moveRows(
    _ rows: [PageID], from source: RowGroup.Key?, to group: RowGroup.Key, in view: ViewID, at spot: ListSpot<PageID>? = nil
  ) async throws(FolioError) -> RowPatch {
    try await moveRows(rows, from: source.map { source in Dictionary(rows.map { ($0, source) }) { first, _ in first } } ?? [:], to: group, in: view, at: spot)
  }

  /// Moves rows that stand in different groups. `sources` names the one each of them leaves; a row that is in the group already only goes to the spot.
  @discardableResult
  public func moveRows(
    _ rows: [PageID], from sources: [PageID: RowGroup.Key], to group: RowGroup.Key, in view: ViewID, at spot: ListSpot<PageID>? = nil
  ) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      let (record, _) = try writer.editing.view(view, transaction)
      if let rule = record.grouping(in: try writer.shape(of: record.database)) {
        for row in rows where sources[row] != group { try writer.place(row, in: group, from: sources[row], rule.field, &transaction) }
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
    try await moveRows([row: day], of: field, endField: endField)
  }

  /// Moves each row to a first day of its own.
  @discardableResult
  public func moveRows(_ days: [PageID: CivilDate], of field: FieldKey, endField: FieldKey? = nil) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      for (row, day) in days.sorted(by: { $0.key < $1.key }) { try writer.move(row, to: day, of: field, endField: endField, &transaction) }
    }.patch
  }

  /// Gives a row its first and last day, as pulling the ends of a bar does; its times stay.
  @discardableResult
  public func setDays(_ days: ClosedRange<CivilDate>, of field: FieldKey, endField: FieldKey? = nil, in row: PageID) async throws(FolioError) -> RowPatch {
    try await setDays([row: days], of: field, endField: endField)
  }

  @discardableResult
  public func setDays(_ days: [PageID: ClosedRange<CivilDate>], of field: FieldKey, endField: FieldKey? = nil) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      for (row, days) in days.sorted(by: { $0.key < $1.key }) { try writer.setDays(days, of: field, endField: endField, in: row, &transaction) }
    }.patch
  }

  /// Moves rows, or one end of them, by days counted from where they stand when it is written, so that steps asked for in quick succession add up. Rows without a
  /// date stay without.
  @discardableResult
  public func shiftRows(
    _ rows: [PageID], _ part: DatedRow.Part = .whole, by days: Int, of field: FieldKey, endField: FieldKey? = nil
  ) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      for row in CellRules.unique(rows) {
        guard let dated = try writer.days(of: field, endField: endField, in: row, transaction) else { continue }
        let moved = dated.days(moving: part, by: days)
        if part == .whole {
          try writer.move(row, to: moved.lowerBound, of: field, endField: endField, &transaction)
        } else if moved != dated.first...dated.last {
          try writer.setDays(moved, of: field, endField: endField, in: row, &transaction)
        }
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

  /// The days a view shows a row on; nil without a date.
  mutating func days(of field: FieldKey, endField: FieldKey?, in row: PageID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> DatedRow? {
    guard let start = try date(of: field, in: row, transaction) else { return nil }
    var last = start.lastDay
    if let endField, endField != field, let end = try date(of: endField, in: row, transaction) { last = end.lastDay }
    return DatedRow(row, start.start, to: last, startMinute: start.startMinute)
  }

  mutating func move(_ row: PageID, to day: CivilDate, of field: FieldKey, endField: FieldKey?, _ transaction: inout WriteTransaction) throws(FolioError) {
    let start = try date(of: field, in: row, transaction)
    try set(.date(start?.moved(to: day) ?? DateValue(day)), of: field, in: row, &transaction)
    guard let start, let endField, endField != field, let end = try date(of: endField, in: row, transaction) else { return }
    try set(.date(end.moved(to: end.start.adding(days: day.dayNumber - start.start.dayNumber))), of: endField, in: row, &transaction)
  }

  mutating func setDays(
    _ days: ClosedRange<CivilDate>, of field: FieldKey, endField: FieldKey?, in row: PageID, _ transaction: inout WriteTransaction
  ) throws(FolioError) {
    let start = try date(of: field, in: row, transaction)
    let endField = endField == field ? nil : endField
    var endMinute = start?.endMinute
    if let endField { endMinute = try date(of: endField, in: row, transaction)?.startMinute }
    // On one day an end before the start would trade places with it, so the row keeps when it starts.
    if days.lowerBound == days.upperBound, let first = start?.startMinute, let last = endMinute, last < first { endMinute = nil }
    guard let endField else {
      return try set(.date(DateValue(days.lowerBound, minute: start?.startMinute, end: days.upperBound, endMinute: endMinute)), of: field, in: row, &transaction)
    }
    try set(.date(DateValue(days.lowerBound, minute: start?.startMinute)), of: field, in: row, &transaction)
    try set(.date(DateValue(days.upperBound, minute: endMinute)), of: endField, in: row, &transaction)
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
