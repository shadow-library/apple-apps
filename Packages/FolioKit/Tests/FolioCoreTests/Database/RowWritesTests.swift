import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Database row writes", TestTimeLimit.standard)
struct RowWritesTests {
  private static let today = DatabaseDay.today

  @Test func shouldTakeBackRowsMadeInAnotherWay() async throws {
    let tasks = try await TaskDatabase.make()
    let row = try await tasks.add("Made from a template", [tasks.points: .number(3)])
    let patch = RowPatch(added: [row], at: tasks.desk.workspace.moment().millis)
    #expect(patch.rows == [row])
    let redo = try await tasks.desk.databases.undo(patch)
    #expect(try await tasks.desk.stored(row)?.trashedAt != nil)
    try await tasks.desk.databases.undo(redo)
    #expect(try await tasks.desk.stored(row)?.trashedAt == nil)
    #expect(try await tasks.desk.cell(tasks.points, in: row) == .number(3))
  }

  @Test func shouldAddRowsWhereAsked() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let first = try await tasks.add("One")
    try await tasks.add("Three")
    try await writes.addRow(to: tasks.id, title: "Two", at: .after(first))
    try await writes.addRow(to: tasks.id, title: "Zero", at: .first)
    try await writes.addRow(to: tasks.id, title: "Four", at: .before(.new()))
    #expect(try await tasks.desk.titles(tasks.id) == ["Zero", "One", "Two", "Three", "Four"])
    let error = await #expect(throws: FolioError.self) { try await writes.addRow(to: first) }
    #expect(error?.reason == .databaseAbsent)
  }

  @Test func shouldTakeBackSeveralWritesAsOne() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let rows = [try await tasks.add("One"), try await tasks.add("Two")]
    let due = FieldKey.property(tasks.due)
    try await writes.moveRow(rows[0], to: Self.today, of: due)
    func days() async throws -> [CellValue?] {
      let cells = try await tasks.desk.workspace.read { reads in try rows.map { try reads.cells(of: $0) } }
      return cells.map { $0[tasks.due] }
    }
    let first = try await writes.moveRow(rows[0], to: Self.today.adding(days: 1), of: due)
    let second = try await writes.moveRow(rows[1], to: Self.today.adding(days: 2), of: due)
    let third = try await writes.moveRow(rows[0], to: Self.today.adding(days: 3), of: due)
    let redo = try await writes.undo(first + second + third)
    #expect(try await days() == [.day(Self.today), nil])
    try await writes.undo(redo)
    #expect(try await days() == [.day(Self.today.adding(days: 3)), .day(Self.today.adding(days: 2))])
  }

  @Test func shouldStartARowWithWhatFilterAndGroupAskFor() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("Board", .board, to: tasks.id)
    try await writes.setGrouping(GroupingRule(.property(tasks.priority)), of: view)
    try await writes.setFilter(
      .all([
        .condition(FilterCondition(.property(tasks.due), .before, .relativeDay(.weekAhead))),
        .condition(FilterCondition(.property(tasks.points), .greater, .number(3))),
        .condition(FilterCondition(.property(tasks.isUrgent), .notEquals, .flag(false))),
        .any([
          .condition(FilterCondition(.property(tasks.notes), .isNotEmpty)),
          .condition(FilterCondition(.property(tasks.labels), .contains, .options([.new(), tasks.labelOptions[1]]))),
        ]),
        .condition(FilterCondition(.property(tasks.status), .notEquals, .options([tasks.statuses[2]]))),
        .condition(FilterCondition(.created, .onOrAfter, .relativeDay(.today))),
      ]), of: view)
    let row = try await writes.addRow(to: tasks.id, title: "New", in: view, group: .option(tasks.priorities[1]))
    let cells = try await tasks.desk.workspace.read { try $0.cells(of: row) }
    #expect(cells[tasks.priority] == .option(tasks.priorities[1]) && cells[tasks.points] == .number(4) && cells[tasks.due] == .day(Self.today.adding(days: 6)))
    #expect(cells[tasks.labels] == .options([tasks.labelOptions[1]]) && cells[tasks.status] == .option(tasks.statuses[0]) && cells[tasks.notes] == nil)
    #expect(cells[tasks.isUrgent] == .checkbox(true))
  }

  @Test func shouldMeetEveryOfferedConditionItCan() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let operands: [(PropertyID, FilterOperand)] = [
      (tasks.notes, .text("abc")), (tasks.points, .number(7)), (tasks.priority, .options([tasks.priorities[2]])), (tasks.labels, .options([tasks.labelOptions[0]])),
      (tasks.status, .options([tasks.statuses[1]])), (tasks.due, .day(Self.today)), (tasks.isUrgent, .flag(true)),
    ]
    let view = try await writes.addView("", .table, to: tasks.id)
    for (property, operand) in operands {
      let type = try #require(try await tasks.desk.stored(property)?.type.known)
      for comparison in FilterOperator.offered(for: type) where comparison != .isNotEmpty {
        let value = comparison.operandKind(for: type.shape) == .span ? .span(.nextMonth) : comparison == .isEmpty ? .none : operand
        try await writes.setFilter(.condition(FilterCondition(.property(property), comparison, value)), of: view)
        let row = try await writes.addRow(to: tasks.id, in: view)
        #expect(try await tasks.desk.snapshot(tasks.id, view).rows.contains { $0.id == row }, "\(type) \(comparison)")
      }
    }
  }

  @Test func shouldLeaveTheGroupedFieldEmptyInTheGroupWithoutAValue() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .board, to: tasks.id)
    let row = try await writes.addRow(to: tasks.id, in: view, group: RowGroup.Key.none)
    #expect(try await tasks.desk.cell(tasks.status, in: row) == nil)
    let other = try await writes.addRow(to: tasks.id, in: view, group: .option(tasks.statuses[1]))
    #expect(try await tasks.desk.cell(tasks.status, in: other) == .option(tasks.statuses[1]))
    let given = try await writes.addRow(to: tasks.id, in: view, group: .option(tasks.statuses[1]), cells: [tasks.status: .option(tasks.statuses[2])])
    #expect(try await tasks.desk.cell(tasks.status, in: given) == .option(tasks.statuses[2]))
  }

  @Test func shouldFillOnlyTheEmptyCellsOfARowMadeElsewhere() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .table, to: tasks.id)
    try await writes.setFilter(.condition(FilterCondition(.property(tasks.points), .equals, .number(2))), of: view)
    let row = try await tasks.desk.addPage("Made", in: .database(tasks.id))
    try await writes.set(.option(tasks.statuses[2]), of: .property(tasks.status), in: [row])
    try await writes.fillRow(row, for: view)
    #expect(try await tasks.desk.workspace.read { try $0.cells(of: row) } == [tasks.status: .option(tasks.statuses[2]), tasks.points: .number(2)])
  }

  @Test func shouldGatherMovedRowsAtTheSpot() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    var rows = [PageID]()
    for title in ["A", "B", "C", "D", "E"] { rows.append(try await tasks.add(title)) }
    let patch = try await writes.moveRows([rows[4], rows[0]], to: .after(rows[2]), in: tasks.id)
    #expect(try await tasks.desk.titles(tasks.id) == ["B", "C", "E", "A", "D"])
    try await writes.undo(patch)
    #expect(try await tasks.desk.titles(tasks.id) == ["A", "B", "C", "D", "E"])
    try await writes.moveRows([rows[1], rows[2]], to: .before(rows[1]), in: tasks.id)
    try await writes.moveRows([rows[4]], to: .last, in: tasks.id)
    #expect(try await tasks.desk.titles(tasks.id) == ["A", "B", "C", "D", "E"])
    try await writes.moveRows([rows[3]], to: .first, in: tasks.id)
    #expect(try await tasks.desk.titles(tasks.id) == ["D", "A", "B", "C", "E"])
  }

  @Test func shouldMoveARowOnWithEachStep() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    var rows = [PageID]()
    for title in ["A", "B", "C", "D", "E"] { rows.append(try await tasks.add(title)) }
    // As they were shown before the first step.
    let shown = [rows[0], rows[2], rows[3], rows[4]]
    let patch = try await writes.moveRow(rows[0], by: 1, among: shown, in: tasks.id)
    #expect(try await tasks.desk.titles(tasks.id) == ["B", "C", "A", "D", "E"], "past the row it is shown with, not only the next one")
    try await writes.moveRow(rows[0], by: 1, among: shown, in: tasks.id)
    #expect(try await tasks.desk.titles(tasks.id) == ["B", "C", "D", "A", "E"])
    try await writes.moveRow(rows[0], by: -1, among: shown, in: tasks.id)
    #expect(try await tasks.desk.titles(tasks.id) == ["B", "C", "A", "D", "E"])
    #expect(try await writes.moveRow(rows[4], by: 1, among: shown, in: tasks.id).isEmpty)
    #expect(!patch.isEmpty)
  }

  @Test func shouldMoveRowsOfDifferentGroupsTogether() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let (home, work) = (tasks.labelOptions[0], tasks.labelOptions[1])
    let garden = try await writes.addOption(OptionDraft("Garden"), to: tasks.labels)
    let rows = [
      try await tasks.add("One", [tasks.labels: .options([home, garden])]), try await tasks.add("Two", [tasks.labels: .options([work])]),
      try await tasks.add("Three", [tasks.labels: .options([garden, home])]), try await tasks.add("Four"),
    ]
    let view = try await writes.addView("", .board, to: tasks.id)
    try await writes.setGrouping(GroupingRule(.property(tasks.labels)), of: view)
    func labels() async throws -> [CellValue?] {
      var labels = [CellValue?]()
      for row in rows { labels.append(try await tasks.desk.cell(tasks.labels, in: row)) }
      return labels
    }
    try await writes.moveRows(rows, from: [rows[0]: .option(home), rows[1]: .option(work), rows[2]: .option(garden), rows[3]: .none], to: .option(garden), in: view)
    #expect(try await labels() == [.options([garden]), .options([garden]), .options([garden, home]), .options([garden])], "the third is in the group already")
    try await writes.set(.options([home, work]), of: .property(tasks.labels), in: [rows[1]])
    try await writes.moveRows([rows[0], rows[1]], from: [rows[0]: .option(garden), rows[1]: .option(home)], to: .none, in: view)
    #expect(try await labels().prefix(2) == [nil, .options([work])], "each row loses the option it is grouped by")
  }

  @Test func shouldNotGroupByWhatNoRowCanBePutInto() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .table, to: tasks.id)
    let files = try await writes.addProperty(PropertyDraft("Files", .files), to: tasks.id)
    for field in [FieldKey.title, .property(files)] {
      let error = await #expect(throws: FolioError.self) { try await writes.setGrouping(GroupingRule(field), of: view) }
      #expect(error?.reason == .databaseInvalidValue)
      #expect(try await tasks.desk.snapshot(tasks.id, view).field(field)?.isGroupable == false)
    }
    // A property can become one of files after the view was grouped by it.
    try await writes.setGrouping(GroupingRule(.property(tasks.notes)), of: view)
    #expect(try await tasks.desk.snapshot(tasks.id, view).field(.property(tasks.notes))?.isGroupable == true)
    try await writes.changeType(of: tasks.notes, to: .files)
    let row = try await writes.addRow(to: tasks.id, title: "New", in: view, group: .text("a.pdf"))
    #expect(try await tasks.desk.cell(tasks.notes, in: row) == nil)
  }

  @Test func shouldChangeOnlyTheGroupARowIsDraggedFrom() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let (home, work) = (tasks.labelOptions[0], tasks.labelOptions[1])
    let other = try await writes.addOption(OptionDraft("Garden"), to: tasks.labels)
    let row = try await tasks.add("One", [tasks.labels: .options([home, work])])
    let view = try await writes.addView("", .board, to: tasks.id)
    try await writes.setGrouping(GroupingRule(.property(tasks.labels)), of: view)
    let patch = try await writes.moveRows([row], from: .option(home), to: .option(other), in: view, at: .first)
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == .options([other, work]))
    try await writes.moveRows([row], from: .option(other), to: .option(work), in: view)
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == .options([work]))
    try await writes.moveRows([row], from: .option(work), to: .none, in: view)
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == nil)
    try await writes.undo(patch)
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == nil, "changed again since")
  }

  @Test func shouldKeepAStatusThatIsAlreadyInThePartItIsMovedTo() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let waiting = try await writes.addOption(OptionDraft("Waiting", group: .active), to: tasks.status)
    let rows = [try await tasks.add("One", [tasks.status: .option(waiting)]), try await tasks.add("Two")]
    let view = try await writes.addView("", .board, to: tasks.id)
    try await writes.editOptions(of: view) { $0.groupsByStatus = true }
    try await writes.moveRows(rows, from: nil, to: .status(.active), in: view)
    #expect(try await tasks.desk.cell(tasks.status, in: rows[0]) == .option(waiting))
    #expect(try await tasks.desk.cell(tasks.status, in: rows[1]) == .option(tasks.statuses[1]))
    #expect(try await tasks.desk.snapshot(tasks.id, view).groups.map(\.rows.count) == [0, 2, 0, 0])
  }

  @Test func shouldKeepADatesPlaceInItsNewWeekMonthOrYear() {
    let date = DateValue(Self.today.adding(days: 2), minute: 600, end: Self.today.adding(days: 4), endMinute: 660)
    let week = GroupValue.date(date, in: Self.today.adding(days: 7), .week, today: Self.today)
    #expect(week.text == "2026-03-18T10:00/2026-03-20T11:00")
    #expect(GroupValue.date(date, in: Self.today, .week, today: Self.today) == date)
    let last = CivilDate(year: 2026, month: 1, day: 31).map { DateValue($0) }
    let february = CivilDate(year: 2026, month: 2, day: 1) ?? Self.today
    #expect(GroupValue.date(last, in: february, .month, today: Self.today).text == "2026-02-28")
    let year = CivilDate(year: 2028, month: 1, day: 1) ?? Self.today
    #expect(GroupValue.date(DateValue(Self.today), in: year, .year, today: Self.today).text == "2028-03-09")
    #expect(GroupValue.date(nil, in: Self.today.startOfMonth, .month, today: Self.today).start == Self.today)
    #expect(GroupValue.date(nil, in: february, .month, today: Self.today).start == february)
    #expect(GroupValue.date(date, in: Self.today, .day, today: Self.today).start == Self.today)
  }

  @Test func shouldTrashAndBringBackRows() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let rows = [try await tasks.add("One"), try await tasks.add("Two")]
    let patch = try await writes.trashRows(rows)
    #expect(try await tasks.desk.titles(tasks.id).isEmpty)
    #expect(try await tasks.desk.stored(rows[0])?.trashedAt != nil)
    let redo = try await writes.undo(patch)
    #expect(try await tasks.desk.titles(tasks.id) == ["One", "Two"])
    try await writes.undo(redo)
    try await writes.restoreRows([rows[1]])
    #expect(try await tasks.desk.titles(tasks.id) == ["Two"])
    let error = await #expect(throws: FolioError.self) { try await writes.trashRows([tasks.id]) }
    #expect(error?.reason == .databaseNotARow)
  }

  @Test func shouldAddUpStepsInTime() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let end = try await writes.addProperty(PropertyDraft("End", .date), to: tasks.id)
    let (due, today) = (FieldKey.property(tasks.due), Self.today)
    let rows = [
      try await tasks.add("One", [tasks.due: .date(DateValue(today, minute: 540)), end: .day(today.adding(days: 1))]), try await tasks.add("Two", [tasks.due: .day(today)]),
      try await tasks.add("Three"),
    ]
    func days(_ row: PageID) async throws -> [String?] {
      [try await tasks.desk.cell(tasks.due, in: row), try await tasks.desk.cell(end, in: row)].map { if case .date(let date)? = $0 { date.text } else { nil } }
    }
    for _ in 0..<3 { try await writes.shiftRows(rows, by: 1, of: due, endField: .property(end)) }
    #expect(try await days(rows[0]) == ["2026-03-12T09:00", "2026-03-13"])
    #expect(try await days(rows[1]) == ["2026-03-12", nil])
    #expect(try await days(rows[2]) == [nil, nil])
    for _ in 0..<2 { try await writes.shiftRows([rows[0]], .last, by: 2, of: due, endField: .property(end)) }
    #expect(try await days(rows[0]) == ["2026-03-12T09:00", "2026-03-17"])
    try await writes.shiftRows([rows[0]], .first, by: 9, of: due, endField: .property(end))
    #expect(try await days(rows[0]) == ["2026-03-17T09:00", "2026-03-17"], "never shorter than a day")
    #expect(try await writes.shiftRows([rows[0]], .last, by: -1, of: due, endField: .property(end)).isEmpty)
    let patch = try await writes.moveRows([rows[1]: today, rows[2]: today], of: due)
    #expect(try await [days(rows[1])[0], days(rows[2])[0]] == ["2026-03-09", "2026-03-09"])
    try await writes.undo(patch)
    #expect(try await [days(rows[1])[0], days(rows[2])[0]] == ["2026-03-12", nil], "one step takes all of them back")
  }

  @Test func shouldKeepWhenARowStartsAsItsEndIsPulledToTheFirstDay() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let end = try await writes.addProperty(PropertyDraft("End", .date), to: tasks.id)
    let (due, today) = (FieldKey.property(tasks.due), Self.today)
    let row = try await tasks.add("One", [tasks.due: .date(DateValue(today, minute: 600, end: today.adding(days: 2), endMinute: 540))])
    try await writes.setDays(today...today, of: due, in: row)
    #expect(try await tasks.desk.cell(tasks.due, in: row) == .date(DateValue(today, minute: 600)))
    let short = try await tasks.add("Two", [tasks.due: .date(DateValue(today, minute: 600, end: today.adding(days: 2), endMinute: 660))])
    try await writes.setDays(today...today, of: due, in: short)
    #expect(try await tasks.desk.cell(tasks.due, in: short) == .date(DateValue(today, minute: 600, end: today, endMinute: 660)))
    let split = try await tasks.add("Three", [tasks.due: .date(DateValue(today, minute: 600)), end: .date(DateValue(today.adding(days: 2), minute: 540))])
    try await writes.setDays(today...today, of: due, endField: .property(end), in: split)
    #expect(try await tasks.desk.cell(tasks.due, in: split) == .date(DateValue(today, minute: 600)))
    #expect(try await tasks.desk.cell(end, in: split) == .day(today))
  }

  @Test func shouldMoveAndStretchARowInTime() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let end = try await writes.addProperty(PropertyDraft("End", .date), to: tasks.id)
    let (due, today) = (FieldKey.property(tasks.due), Self.today)
    let row = try await tasks.add("One", [tasks.due: .date(DateValue(today, minute: 540)), end: .day(today.adding(days: 3))])
    try await writes.moveRow(row, to: today.adding(days: 10), of: due, endField: .property(end))
    #expect(try await tasks.desk.cell(tasks.due, in: row) == .date(DateValue(today.adding(days: 10), minute: 540)))
    #expect(try await tasks.desk.cell(end, in: row) == .day(today.adding(days: 13)))
    try await writes.setDays(today...today.adding(days: 1), of: due, endField: .property(end), in: row)
    #expect(try await tasks.desk.cell(tasks.due, in: row) == .date(DateValue(today, minute: 540)))
    #expect(try await tasks.desk.cell(end, in: row) == .day(today.adding(days: 1)))
    let ranged = try await tasks.add("Two", [tasks.due: .date(DateValue(today, end: today.adding(days: 2)))])
    try await writes.moveRow(ranged, to: today.adding(days: 1), of: due)
    #expect(try await tasks.desk.cell(tasks.due, in: ranged) == .date(DateValue(today.adding(days: 1), end: today.adding(days: 3))))
    try await writes.setDays(today...today, of: due, in: ranged)
    #expect(try await tasks.desk.cell(tasks.due, in: ranged) == .day(today))
    let undated = try await tasks.add("Three")
    try await writes.moveRow(undated, to: today, of: due, endField: .property(end))
    #expect(try await tasks.desk.workspace.read { try $0.cells(of: undated)[tasks.due] } == .day(today))
    let error = await #expect(throws: FolioError.self) { try await writes.moveRow(row, to: today, of: .created) }
    #expect(error?.reason == .databaseComputedField)
  }
}

@Suite("Database view writes", TestTimeLimit.standard)
struct ViewWritesTests {
  @Test func shouldStartEachLayoutWithWhatItNeeds() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    var views = [ViewLayout: ViewRecord]()
    for layout in ViewLayout.allCases { views[layout] = try await tasks.desk.stored(try await writes.addView("", layout, to: tasks.id)) }
    #expect(views[.board]?.grouping?.field == .property(tasks.status))
    #expect(views[.calendar]?.options.dateField == .property(tasks.due) && views[.timeline]?.options.dateField == .property(tasks.due))
    #expect(views[.table]?.columns.isEmpty == true && views[.calendar]?.columns == [ViewColumn(.title)])
    #expect(views[.gallery]?.columns.map(\.field) == [.title, .property(tasks.notes), .property(tasks.points), .property(tasks.priority)])
    #expect(try await tasks.desk.workspace.read { try $0.views(of: tasks.id).compactMap(\.layout.known) } == ViewLayout.allCases)
  }

  @Test func shouldKeepTheLastView() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let standing = try await tasks.desk.snapshot(tasks.id)
    #expect(standing.views.isEmpty && standing.layout == .table)
    let refused = await #expect(throws: FolioError.self) { try await writes.deleteView(standing.view.id) }
    #expect(refused?.reason == .databaseLastView)
    try await writes.renameView(standing.view.id, to: "All")
    #expect(try await tasks.desk.snapshot(tasks.id).views.map(\.name) == ["All"])
    let error = await #expect(throws: FolioError.self) { try await writes.deleteView(standing.view.id) }
    #expect(error?.reason == .databaseLastView)
    let second = try await writes.duplicateView(standing.view.id)
    #expect(try await tasks.desk.stored(second)?.name == "All 2")
    try await writes.deleteView(standing.view.id)
    #expect(try await tasks.desk.snapshot(tasks.id, standing.view.id).view.id == second)
    try await writes.restoreView(standing.view.id)
    try await writes.moveView(second, to: .first)
    #expect(try await tasks.desk.snapshot(tasks.id).views.map(\.name) == ["All 2", "All"])
  }

  @Test func shouldKeepTheNamesItStoresUnder() throws {
    let database = try #require(PageID("00000000-0000-7000-8000-000000000001"))
    #expect(ViewRecord.fallback(of: database).id.text == "38717706-4b9f-8fa9-b4ce-fc50a624e1e3")
    var options = ViewOptions()
    options.groupsByStatus = true
    options.icon = .emoji("🌿")
    options.fitsPictures = true
    options.sharesLanes = true
    #expect(options.members == ["status_groups": true, "icon": ["emoji": "🌿"], "fit": true, "shared_lanes": true])
    options.groupsByStatus = false
    options.fitsPictures = false
    options.sharesLanes = false
    options.icon = nil
    #expect(options.isEmpty)
  }

  @Test func shouldShowTheSameStandInOnEveryDevice() async throws {
    let tasks = try await TaskDatabase.make()
    let other = try TestDesk(seed: 2)
    try await tasks.desk.send(to: other)
    let id = try await tasks.desk.snapshot(tasks.id).view.id
    try await tasks.desk.databases.renameView(id, to: "Here")
    try await other.databases.setSorts([SortRule(.title)], of: id)
    try await tasks.desk.exchange(with: other)
    let views = try await tasks.desk.snapshot(tasks.id).views
    #expect(views.map(\.id) == [id] && views.first?.sorts == [SortRule(.title)])
    #expect(try await other.snapshot(tasks.id).views == views)
  }

  @Test func shouldKeepAViewsSettingsThroughLayouts() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .table, to: tasks.id)
    try await writes.setSorts([SortRule(.title), SortRule(.created), SortRule(.title, ascending: false)], of: view)
    try await writes.setFilter(.all([]), of: view)
    try await writes.setLayout(.board, of: view)
    try await writes.setLayout(.timeline, of: view)
    let changed = try #require(try await tasks.desk.stored(view))
    #expect(changed.sorts == [SortRule(.title), SortRule(.created)] && changed.filter == nil && changed.grouping?.field == .property(tasks.status))
    #expect(changed.options.dateField == .property(tasks.due))
    var deep = FilterNode.condition(FilterCondition(.title, .isEmpty))
    for _ in 1..<FilterNode.maximumDepth { deep = .all([deep]) }
    try await writes.setFilter(deep, of: view)
    #expect(try await tasks.desk.stored(view)?.filter == deep)
    let deeper = FilterNode.any([deep])
    let error = await #expect(throws: FolioError.self) { try await writes.setFilter(deeper, of: view) }
    #expect(error?.reason == .databaseFilterTooDeep)
  }

  @Test func shouldArrangeColumns() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .table, to: tasks.id)
    try await writes.setColumns([.property(tasks.notes), .title], visible: false, of: view)
    try await writes.setColumns([.tags], visible: true, of: view)
    try await writes.moveColumn(.property(tasks.due), to: .after(.title), in: view)
    try await writes.setWidth(5, of: .property(tasks.points), in: view)
    let columns = try await tasks.desk.snapshot(tasks.id, view).columns
    #expect(
      columns.map(\.key) == [
        .title, .property(tasks.due), .property(tasks.points), .property(tasks.priority), .property(tasks.labels), .property(tasks.status), .property(tasks.isUrgent), .tags,
      ])
    #expect(columns[2].width == ViewDefaults.widths.lowerBound)
    try await writes.setWidth(nil, of: .property(tasks.points), in: view)
    #expect(try await tasks.desk.snapshot(tasks.id, view).field(.property(tasks.points))?.width == ViewDefaults.width(of: .type(.number)))
    let gallery = try await writes.addView("", .gallery, to: tasks.id)
    try await writes.setColumns([.property(tasks.due)], visible: true, of: gallery)
    try await writes.moveColumn(.property(tasks.due), to: .before(.property(tasks.notes)), in: gallery)
    #expect(
      try await tasks.desk.snapshot(tasks.id, gallery).columns.map(\.key)
        == [.title, .property(tasks.due), .property(tasks.notes), .property(tasks.points), .property(tasks.priority)])
  }

  @Test func shouldGiveAPropertyThatComesBackItsColumn() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .table, to: tasks.id)
    try await writes.moveColumn(.property(tasks.due), to: .first, in: view)
    try await writes.deleteProperty(tasks.due)
    try await writes.moveColumn(.property(tasks.points), to: .last, in: view)
    try await writes.restoreProperty(tasks.due)
    let columns = try await tasks.desk.snapshot(tasks.id, view).columns
    #expect(columns.first?.key == .property(tasks.due) && columns.last?.key == .property(tasks.points))
  }

  @Test func shouldHideGroupsOfABoardThatNamesNoField() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .board, to: tasks.id)
    try await writes.setGrouping(nil, of: view)
    try await writes.setGroups([.none, .option(tasks.statuses[2])], hidden: true, of: view)
    try await writes.setGroups([.option(tasks.statuses[2])], hidden: false, of: view)
    let board = BoardLayout(try await tasks.desk.snapshot(tasks.id, view))
    #expect(board.columns.map(\.key) == tasks.statuses.map { .option($0) } && board.hidden.map(\.key) == [.none])
    try await writes.setCalculation(.sum, of: .property(tasks.points), in: view)
    #expect(try await tasks.desk.stored(view)?.options.calculations == [.property(tasks.points): .sum])
    try await writes.setCalculation(nil, of: .property(tasks.points), in: view)
    #expect(try await tasks.desk.stored(view)?.options.calculations.isEmpty == true)
  }
}

@Suite("Database paste", TestTimeLimit.standard)
struct GridPasteTests {
  private static let english = Locale(identifier: "en_US")

  @Test func shouldReadQuotedCells() {
    #expect(ClipboardGrid.rows(in: "a\tb\r\nc\t\"two\nlines \"\"quoted\"\"\"\n") == [["a", "b"], ["c", "two\nlines \"quoted\""]])
    #expect(ClipboardGrid.rows(in: "5\" pipe\t\"open\nx") == [["5\" pipe", "\"open"], ["x"]])
    #expect(ClipboardGrid.rows(in: "").isEmpty && ClipboardGrid.rows(in: "\n\t\n") == [[""], ["", ""]])
    #expect(ClipboardGrid.rows(in: "a\n\nb") == [["a"], [""], ["b"]] && ClipboardGrid.rows(in: "a\n\n\n") == [["a"], [""], [""]])
    #expect(ClipboardGrid.rows(in: "\"\"\t\"\"\"\"") == [["", "\""]])
  }

  @Test(arguments: 0..<40)
  func shouldReadBackEveryGridItWrites(seed: Int) {
    var random = DatabaseRandom(seed: UInt64(seed))
    let pieces = ["a", "\"", "\t", "\n", " ", ",", "é", "\r\n", "👩‍👩‍👧"]
    let grid = (0..<4).map { _ in (0..<3).map { _ in (0..<Int.random(in: 0...4, using: &random)).compactMap { _ in pieces.randomElement(using: &random) }.joined() } + ["end"] }
    #expect(ClipboardGrid.rows(in: ClipboardGrid.text(of: grid)) == grid)
  }

  @Test func shouldFillCellsAndGrowRows() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    try await tasks.add("One", [tasks.points: .number(9)])
    let row = try await tasks.add("Two", [tasks.points: .number(9)])
    let snapshot = try await tasks.desk.snapshot(tasks.id)
    let target = try #require(GridTarget(snapshot, from: row, .title))
    let grid = [["Second", "note", "", "high"], ["Third", "", "x", "Urgent", "Home, New"], ["Fourth"]]
    let result = try await writes.paste(grid, into: target, locale: Self.english)
    #expect(result.added.count == 2 && result.skipped == [GridPaste.Position(row: 1, column: 2)])
    let after = try await tasks.desk.snapshot(tasks.id)
    #expect(after.rows.map(\.title) == ["One", "Second", "Third", "Fourth"])
    #expect(after.rows.map { $0[.property(tasks.points)] } == [.number(9), .empty, .empty, .empty])
    let text = ValueText(after.lookup, form: .data, locale: Self.english)
    #expect(
      after.grid(fields: [.title, .property(tasks.priority), .property(tasks.labels), .property(tasks.status)], as: text) == [
        ["One", "", "", "To Do"], ["Second", "High", "", "To Do"], ["Third", "Urgent", "Home, New", "To Do"], ["Fourth", "", "", "To Do"],
      ])
    let redo = try await writes.undo(result.patch)
    #expect(try await tasks.desk.snapshot(tasks.id).rows.map { $0[.property(tasks.points)] } == [.number(9), .number(9)])
    #expect(try await tasks.desk.titles(tasks.id) == ["One", "Two"])
    #expect(try await tasks.desk.stored(result.added[0])?.title == "Third", "a row in the trash keeps what it says")
    try await writes.undo(redo)
    #expect(try await tasks.desk.snapshot(tasks.id).rows == after.rows)
  }

  @Test func shouldEmptyWhatBlankRowsArePastedOver() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    for title in ["One", "Two", "Three"] { try await tasks.add(title, [tasks.points: .number(9)]) }
    let rows = try await tasks.desk.snapshot(tasks.id).rows.map(\.id)
    let points = FieldKey.property(tasks.points)
    func shown() async throws -> [ComputedValue] { try await tasks.desk.snapshot(tasks.id).rows.map { $0[points] } }
    let grid = ClipboardGrid.rows(in: "1\n\n\n")
    #expect(try await writes.paste(grid, into: GridTarget(tasks.id, rows: Array(rows.prefix(2)), fields: [points]), locale: Self.english).added.isEmpty)
    #expect(try await shown() == [.number(1), .empty, .number(9)], "blank rows beyond the last one add none")
    try await writes.paste([[GridCell()]], into: GridTarget(tasks.id, rows: [rows[2]], fields: [points]), locale: Self.english)
    #expect(try await shown() == [.number(1), .empty, .empty])
  }

  @Test func shouldPasteTheVeryOptionsPagesAndTagsThatWereCopied() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let people = try await tasks.desk.newDatabase("People")
    var draft = PropertyDraft("Owner", .relation)
    draft.config.relatedDatabase = people
    let owner = try await writes.addProperty(draft, to: tasks.id)
    let others = try await writes.addProperty(PropertyDraft("Others", .multiSelect), to: tasks.id)
    let (first, second, unnamed) = (
      try await writes.addRow(to: people, title: "Ada"), try await writes.addRow(to: people, title: "Ada"), try await writes.addRow(to: people, title: "")
    )
    let comma = try await writes.addOption(OptionDraft("Smith, John"), to: tasks.labels)
    let copied = [
      try await tasks.add("One", [owner: .relation([second]), tasks.labels: .options([tasks.labelOptions[0], comma])]), try await tasks.add("Two", [owner: .relation([unnamed])]),
    ]
    let rows = [try await tasks.add("Three", [owner: .relation([first])]), try await tasks.add("Four", [owner: .relation([first])])]
    let fields: [FieldKey] = [.property(owner), .property(tasks.labels)]
    let snapshot = try await tasks.desk.snapshot(tasks.id)
    let cells = snapshot.cells(of: copied, fields: fields, as: ValueText(snapshot.lookup, form: .data, locale: Self.english))
    #expect(cells.map { $0.map(\.text) } == [["Ada", "Home, Smith, John"], ["", ""]])
    #expect(try await writes.paste(cells, into: GridTarget(tasks.id, rows: rows, fields: fields), locale: Self.english).skipped.isEmpty)
    #expect(try await tasks.desk.cell(owner, in: rows[0]) == .relation([second]))
    #expect(try await tasks.desk.cell(owner, in: rows[1]) == .relation([unnamed]))
    #expect(try await tasks.desk.cell(tasks.labels, in: rows[0]) == .options([tasks.labelOptions[0], comma]))
    try await writes.fill(GridTarget(tasks.id, rows: rows, fields: [.property(others)]), with: cells[0][1], locale: Self.english)
    let named = try await tasks.desk.optionRecords(of: others)
    #expect(named.map(\.name) == ["Home", "Smith, John"], "another property gets options of the same names")
    #expect(try await tasks.desk.cell(others, in: rows[1]) == .options(named.map(\.id)))
    try await writes.paste([[cells[0][0]]], into: GridTarget(tasks.id, rows: rows, fields: [.property(tasks.notes)]), locale: Self.english)
    #expect(try await tasks.desk.cell(tasks.notes, in: rows[0]) == .words("Ada"), "where only words fit they are written")
  }

  @Test func shouldFillMoreCellsThanAPasteMay() async throws {
    let tasks = try await TaskDatabase.make()
    let rows = [try await tasks.add("One", [tasks.points: .number(9)]), try await tasks.add("Two", [tasks.points: .number(9)])]
    try await tasks.desk.workspace.write { _, transaction in try PageRecord.edit(rows[1], in: &transaction) { $0.isLocked = true } }
    let target = GridTarget(tasks.id, rows: Array(repeating: rows[0], count: GridTarget.maximumCells) + [rows[1]], fields: [.property(tasks.points), .created])
    let result = try await tasks.desk.databases.fill(target, locale: Self.english)
    #expect(result.skipped == [GridPaste.Position(row: GridTarget.maximumCells, column: 0)])
    #expect(try await tasks.desk.cell(tasks.points, in: rows[0]) == nil)
    #expect(try await tasks.desk.cell(tasks.points, in: rows[1]) == .number(9))
  }

  @Test func shouldCopyAndPasteTheSameValues() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    try await writes.configureProperty(tasks.points) { $0.numberStyle = .percent }
    try await tasks.add(
      "One",
      [
        tasks.notes: .words("a\tb\n\"c\""), tasks.points: .number(Decimal(string: "0.125") ?? 0), tasks.priority: .option(tasks.priorities[0]),
        tasks.labels: .options(tasks.labelOptions),
        tasks.due: .date(DateValue(DatabaseDay.today, minute: 90, end: DatabaseDay.today.adding(days: 1), endMinute: 5)), tasks.isUrgent: .checkbox(true),
      ])
    let snapshot = try await tasks.desk.snapshot(tasks.id)
    let posix = Locale(identifier: "en_US_POSIX")
    let copied = ClipboardGrid.text(of: snapshot.grid(as: ValueText(snapshot.lookup, form: .data, locale: posix)))
    try await writes.paste(ClipboardGrid.rows(in: copied), into: try #require(GridTarget(snapshot, .title)), locale: posix)
    let rows = try await tasks.desk.snapshot(tasks.id).rows
    #expect(rows.count == 2)
    for field in snapshot.columns { #expect(rows[0][field.key] == rows[1][field.key], "\(field.name)") }
  }

  @Test func shouldPassOverWhatCannotBeWritten() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let formula = try await writes.addProperty(PropertyDraft("Sum", .formula), to: tasks.id)
    let rows = [try await tasks.add("One"), try await tasks.add("Two")]
    try await tasks.desk.workspace.write { _, transaction in try PageRecord.edit(rows[0], in: &transaction) { $0.isLocked = true } }
    let target = GridTarget(tasks.id, rows: rows, fields: [.property(tasks.points), .property(formula), .created, .property(tasks.notes)])
    let result = try await writes.paste([["1", "2", "3", "4", "5"], ["1", "2", "3", "4", "5"]], into: target, locale: Self.english)
    #expect(result.skipped == [GridPaste.Position(row: 0, column: 0), GridPaste.Position(row: 0, column: 3)])
    #expect(try await tasks.desk.cell(tasks.points, in: rows[1]) == .number(1))
    #expect(try await tasks.desk.cell(tasks.notes, in: rows[1]) == .words("4"))
    let huge = Array(repeating: Array(repeating: "1", count: 4), count: GridTarget.maximumCells / 4 + 1)
    let error = await #expect(throws: FolioError.self) { try await writes.paste(huge, into: target, locale: Self.english) }
    #expect(error?.reason == .databasePasteTooLarge)
  }
}
