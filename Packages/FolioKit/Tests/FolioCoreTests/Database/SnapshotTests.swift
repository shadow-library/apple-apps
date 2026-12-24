import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Database snapshot", TestTimeLimit.standard)
struct SnapshotTests {
  private static let today = DatabaseDay.today

  @Test func shouldBeNothingForAPageThatIsNoDatabase() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page")
    let context = desk.databaseContext()
    #expect(try await desk.workspace.read { try DatabaseSnapshot.load(page, context: context, in: $0) } == nil)
    #expect(try await desk.workspace.read { try DatabaseSnapshot.load(.new(), context: context, in: $0) } == nil)
    let empty = try await desk.snapshot(try await desk.newDatabase())
    #expect(empty.rows.isEmpty && empty.groups.isEmpty && empty.columns.map(\.key) == [.title] && empty.totalRows == 0)
    #expect(BoardLayout(empty).columns.map(\.key) == [.none])
  }

  @Test func shouldSortBySeveralFieldsWithEmptyValuesLast() async throws {
    let tasks = try await TaskDatabase.make()
    let (low, medium, high) = (tasks.priorities[0], tasks.priorities[1], tasks.priorities[2])
    try await tasks.add("b", [tasks.priority: .option(high), tasks.points: .number(1)])
    try await tasks.add("a10", [tasks.priority: .option(low)])
    try await tasks.add("A2", [tasks.priority: .option(medium), tasks.points: .number(3)])
    try await tasks.add("c", [tasks.points: .number(2)])
    try await tasks.add("b", [tasks.priority: .option(low), tasks.points: .number(3)])
    func titles(_ sorts: [SortRule]) async throws -> [String] { try await tasks.desk.titles(tasks.id) { $0.sorts = sorts } }
    #expect(try await titles([]) == ["b", "a10", "A2", "c", "b"])
    #expect(try await titles([SortRule(.title)]) == ["A2", "a10", "b", "b", "c"])
    #expect(try await titles([SortRule(.property(tasks.priority)), SortRule(.title, ascending: false)]) == ["b", "a10", "A2", "b", "c"])
    #expect(try await titles([SortRule(.property(tasks.priority), ascending: false)]) == ["b", "A2", "a10", "b", "c"], "no priority stays last")
    #expect(try await titles([SortRule(.property(tasks.points))]) == ["b", "c", "A2", "b", "a10"])
    #expect(try await titles([SortRule(.property(.new())), SortRule(.property(tasks.points), ascending: false)]) == ["A2", "b", "c", "b", "a10"])
  }

  @Test func shouldFilterByEveryKindOfField() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let tag = try await tasks.desk.workspace.write { moment, transaction in
      let tag = TagRecord(id: moment.newID(), name: "Home")
      try tag.create(in: &transaction)
      return tag.id
    }
    let row = try await tasks.add("One", [tasks.due: .day(Self.today), tasks.isUrgent: .checkbox(true)])
    try await tasks.add("Two", [tasks.due: .day(Self.today.adding(days: 30)), tasks.priority: .option(tasks.priorities[0])])
    try await writes.setTag(tag, true, on: [row])
    func titles(_ condition: FilterCondition) async throws -> [String] { try await tasks.desk.titles(tasks.id) { $0.filter = .condition(condition) } }
    #expect(try await titles(FilterCondition(.tags, .contains, .tags([tag]))) == ["One"])
    #expect(try await titles(FilterCondition(.property(tasks.due), .within, .span(.nextWeek))) == ["One"])
    #expect(try await titles(FilterCondition(.property(tasks.isUrgent), .equals, .flag(false))) == ["Two"])
    #expect(try await titles(FilterCondition(.property(tasks.priority), .isEmpty)) == ["One"])
    #expect(try await titles(FilterCondition(.created, .equals, .relativeDay(.today))) == ["One", "Two"])
    #expect(try await titles(FilterCondition(.title, .startsWith, .text("t"))) == ["Two"])
    #expect(try await titles(FilterCondition(.property(tasks.priority), .contains, .options([.new()]))) == ["One", "Two"], "a deleted option asks nothing")
    let snapshot = try await tasks.desk.snapshot(tasks.id) { $0.filter = .condition(FilterCondition(.title, .equals, .text("one"))) }
    #expect(snapshot.totalRows == 2 && snapshot.rows.count == 1)
  }

  @Test func shouldReadAHiddenFieldThatIsAskedFor() async throws {
    let tasks = try await TaskDatabase.make()
    try await tasks.add("One", [tasks.points: .number(3)])
    let context = tasks.desk.databaseContext()
    let points = FieldKey.property(tasks.points)
    var view = ViewRecord.fallback(of: tasks.id)
    view.columns = [ViewColumn(.title), ViewColumn(points, visible: false)]
    let shown = view
    for more in [Set<FieldKey>(), [points, .property(.new())]] {
      let row = try await tasks.desk.workspace.read { try DatabaseSnapshot.load(tasks.id, as: shown, more: more, context: context, in: $0) }?.rows.first
      #expect(row?.holds(points) == !more.isEmpty && row?[points] == (more.isEmpty ? .empty : .number(3)))
    }
  }

  @Test func shouldShowOnlyTheFirstRowsWhereThereIsLittleRoom() async throws {
    let tasks = try await TaskDatabase.make()
    for number in 1...5 { try await tasks.add("Task \(number)", [tasks.points: .number(Decimal(number))]) }
    let whole = try await tasks.desk.snapshot(tasks.id) { $0.options.calculations = [.property(tasks.points): .sum] }
    let part = whole.showing(first: 2)
    #expect(part.rows.map(\.title) == ["Task 1", "Task 2"] && part.omittedRows == 3)
    #expect(part.calculations == whole.calculations && part.totalRows == 5)
    #expect(whole.showing(first: 5) == whole && whole.omittedRows == 0)
    #expect(whole.showing(first: -1).omittedRows == 5)
    let grouped = try await tasks.desk.snapshot(tasks.id) { $0.grouping = GroupingRule(.property(tasks.priority)) }
    #expect(grouped.showing(first: 1) == grouped, "the size of a group is read from its rows")
  }

  @Test func shouldSearchTheFieldsAViewShows() async throws {
    let tasks = try await TaskDatabase.make()
    try await tasks.add("Buy milk", [tasks.priority: .option(tasks.priorities[2]), tasks.notes: .words("Oat")])
    try await tasks.add("Sell milk")
    #expect(try await tasks.desk.snapshot(tasks.id, search: " MILK  hig").rows.map(\.title) == ["Buy milk"])
    #expect(try await tasks.desk.snapshot(tasks.id, search: "milk").rows.count == 2)
    let view = try await tasks.desk.databases.addView("", .table, to: tasks.id)
    try await tasks.desk.databases.setColumns([.property(tasks.notes)], visible: false, of: view)
    #expect(try await tasks.desk.snapshot(tasks.id, view, search: "oat").rows.isEmpty)
  }

  @Test func shouldGroupByOptionsInTheirOrder() async throws {
    let tasks = try await TaskDatabase.make()
    try await tasks.add("One", [tasks.labels: .options(tasks.labelOptions), tasks.points: .number(2)])
    try await tasks.add("Two", [tasks.labels: .options([tasks.labelOptions[1]]), tasks.points: .number(3)])
    try await tasks.add("Three")
    let snapshot = try await tasks.desk.snapshot(tasks.id) { view in
      view.grouping = GroupingRule(.property(tasks.labels), hidden: [tasks.labelOptions[0].text])
      view.options.calculations = [.property(tasks.points): .sum, .title: .countAll]
    }
    #expect(snapshot.groups.map(\.key) == [.option(tasks.labelOptions[0]), .option(tasks.labelOptions[1]), .none])
    #expect(snapshot.groups.map { $0.rows.map(\.title) } == [["One"], ["One", "Two"], ["Three"]] && snapshot.groups.map(\.isHidden) == [true, false, false])
    #expect(snapshot.groups.map { $0.calculations[.property(tasks.points)] } == [.number(2), .number(5), .empty])
    #expect(snapshot.calculations == [.property(tasks.points): .number(5), .title: .number(3)])
    let priorities = try await tasks.desk.snapshot(tasks.id) { $0.grouping = GroupingRule(.property(tasks.priority), hidesEmpty: true) }
    #expect(priorities.groups.map(\.key) == [.none])
  }

  @Test func shouldGroupByEveryOtherKindOfValue() async throws {
    let tasks = try await TaskDatabase.make()
    try await tasks.add("One", [tasks.points: .number(10), tasks.due: .day(Self.today), tasks.notes: .words("b"), tasks.isUrgent: .checkbox(true)])
    try await tasks.add("Two", [tasks.points: .number(9), tasks.due: .day(Self.today.adding(days: -1)), tasks.notes: .words(" b ")])
    try await tasks.add("Three", [tasks.points: .number(10), tasks.due: .day(Self.today.adding(days: -40)), tasks.notes: .words("a")])
    func keys(_ rule: GroupingRule) async throws -> [String] { try await tasks.desk.snapshot(tasks.id) { $0.grouping = rule }.groups.map(\.key.text) }
    #expect(try await keys(GroupingRule(.property(tasks.points))) == ["number:9", "number:10", "none"])
    #expect(try await keys(GroupingRule(.property(tasks.notes), hidesEmpty: true)) == ["text:a", "text:b"])
    #expect(try await keys(GroupingRule(.property(tasks.isUrgent))) == ["flag:false", "flag:true"])
    #expect(try await keys(GroupingRule(.property(tasks.due), granularity: .week, hidesEmpty: true)) == ["week:2026-01-26", "week:2026-03-02", "week:2026-03-09"])
    #expect(try await keys(GroupingRule(.property(tasks.due), granularity: .month, hidesEmpty: true)) == ["month:2026-01-01", "month:2026-03-01"])
    #expect(try await keys(GroupingRule(.property(tasks.due), granularity: .day)).count == 4)
    #expect(try await keys(GroupingRule(.created, granularity: .year, hidesEmpty: true)) == ["year:2026-01-01"])
    let sunday = RowGroup.Key.date(Self.today.adding(days: -1), .week)
    #expect(sunday.text == "week:2026-03-09" && RowGroup.Key.date(Self.today, .week).text == sunday.text, "one name whichever day a week starts on")
  }

  @Test func shouldGroupAStatusByItsParts() async throws {
    let tasks = try await TaskDatabase.make()
    try await tasks.add("One", [tasks.status: .option(tasks.statuses[1])])
    let snapshot = try await tasks.desk.snapshot(tasks.id) { view in
      view.layout = .known(.board)
      view.options.groupsByStatus = true
    }
    #expect(snapshot.groups.map(\.key) == [.status(.todo), .status(.active), .status(.done), .none] && snapshot.groups.map(\.rows.count) == [0, 1, 0, 0])
  }

  @Test func shouldLeaveOutTrashedRowsAndShowNewerTypesAsUnsupported() async throws {
    let tasks = try await TaskDatabase.make()
    let row = try await tasks.add("One", [tasks.notes: .words("x")])
    let gone = try await tasks.add("Two")
    try await tasks.desk.databases.trashRows([gone])
    try await tasks.desk.workspace.write { _, transaction in
      try PropertyRecord.edit(tasks.notes, in: &transaction) { $0.type = .unknown("hologram") }
      try CellRecord(row: row, property: tasks.points, value: .unknown(["hologram": 1])).save(in: &transaction)
      try CellRecord(row: row, property: tasks.priority, value: .words("low")).save(in: &transaction)
    }
    let snapshot = try await tasks.desk.snapshot(tasks.id)
    #expect(snapshot.rows.count == 1 && snapshot.totalRows == 1)
    #expect(snapshot.rows[0][.property(tasks.notes)] == .unsupported && snapshot.rows[0][.property(tasks.points)] == .unsupported)
    #expect(snapshot.rows[0][.property(tasks.priority)] == .options([tasks.priorities[0]]))
    #expect(snapshot.field(.property(tasks.notes))?.form == .unsupported("hologram") && snapshot.field(.property(tasks.notes))?.isEditable == false)
    let error = await #expect(throws: FolioError.self) { try await tasks.desk.databases.set(.words("y"), of: .property(tasks.notes), in: [row]) }
    #expect(error?.reason == .databaseUnsupportedType)
  }

  @Test func shouldTellARowsWholeStory() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let view = try await writes.addView("", .table, to: tasks.id)
    try await writes.setColumns([.property(tasks.notes)], visible: false, of: view)
    let row = try await tasks.add("One", [tasks.notes: .text(RichText("bold", InlineStyle(marks: .bold))), tasks.points: .number(2)])
    let context = tasks.desk.databaseContext()
    let detail = try #require(try await tasks.desk.workspace.read { try RowDetail.load(row, view: view, context: context, in: $0) })
    #expect(detail.items.map(\.field.name).prefix(7) == ["Notes", "Points", "Priority", "Labels", "Status", "Due", "Urgent"] && detail.items.count == 10)
    #expect(detail[.property(tasks.notes)]?.stored == .text(RichText("bold", InlineStyle(marks: .bold))) && detail[.property(tasks.notes)]?.field.isVisible == false)
    #expect(detail[.property(tasks.due)]?.value == .empty && detail[.created]?.value == .date(DateValue(Self.today, minute: 540)))
    try await writes.trashRows([row])
    #expect(try await tasks.desk.workspace.read { try RowDetail.load(row, context: context, in: $0)?[.property(tasks.points)]?.value } == .number(2))
    #expect(try await tasks.desk.workspace.read { try RowDetail.load(tasks.id, context: context, in: $0) } == nil)
  }

  @Test func shouldOfferRowsByTheirTitles() async throws {
    let tasks = try await TaskDatabase.make()
    for title in ["My café", "Cafeteria", "Tea", "Cafe"] { try await tasks.add(title) }
    try await tasks.desk.databases.trashRows([try #require(try await tasks.desk.snapshot(tasks.id).rows.last?.id)])
    func choices(_ text: String, _ limit: Int = 50) async throws -> RowChoices {
      try await tasks.desk.workspace.read { try RowChoices.load(of: tasks.id, matching: text, limit: limit, in: $0) }
    }
    #expect(try await choices(" CAFE").rows.map(\.label.title) == ["Cafeteria", "My café"])
    let first = try await choices("", 2)
    #expect(first.rows.map(\.label.title) == ["My café", "Cafeteria"] && first.hasMore)
    #expect(try await choices("", 3).hasMore == false)
    #expect(try await choices("caf", 1).hasMore)
  }

  @Test func shouldPreviewTheBeginningOfPages() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    let file = try await desk.workspace.addFile(Data([1, 2, 3]), name: "a.png", type: "public.png", size: (10, 20))
    var attributes = BlockAttributes()
    attributes.file = file
    let picture = Block(.image, "", attributes: attributes)
    let long = (0..<30).map { BlockBranch(Block(.paragraph, RichText("Line \($0)"))) }
    let rows = [
      try await desk.addPage("Long", [BlockBranch(Block(.heading1, " ")), BlockBranch(picture)] + long, in: .database(database)),
      try await desk.addPage("Empty", in: .database(database)),
    ]
    let previews = try await desk.workspace.read { try RowPreviews.load(rows, lines: 3, in: $0) }
    #expect(previews[rows[0]]?.lines == ["Line 0", "Line 1", "Line 2"] && previews[rows[0]]?.picture == file && previews[rows[1]] == nil)
    let snapshot = try await desk.snapshot(database) { $0.options.preview = .content }
    #expect(snapshot.picture(of: snapshot.rows[0], previews: previews) == .file(file) && snapshot.picture(of: snapshot.rows[1], previews: previews) == nil)
  }

  @Test func shouldRecordHowLongALargeDatabaseTakes() async throws {
    let desk = try TestDesk()
    let large = try await LargeDatabase.make(rows: 10_000, in: desk)
    let properties = large.properties.map { FieldKey.property($0.id) }
    let clock = ContinuousClock()
    var view = ViewRecord.fallback(of: large.database)
    for name in ["plain", "sorted, filtered, grouped"] {
      let shown = view
      let start = clock.now
      let snapshot = try await desk.snapshot(large.database) { $0 = shown }
      print("10,000 rows, \(name): \(start.duration(to: clock.now))")
      #expect(snapshot.totalRows == 10_000 && !snapshot.rows.isEmpty)
      view.sorts = [SortRule(properties[1]), SortRule(properties[4], ascending: false)]
      view.filter = .condition(FilterCondition(properties[0], .contains, .text("7")))
      view.grouping = GroupingRule(properties[2])
      view.options.calculations = [properties[1]: .average]
    }
  }
}
