import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

/// What a database shows of views, columns and properties a newer build wrote.
@Suite("Databases of a newer version", TestTimeLimit.quick)
struct NewerDatabaseTests {
  private static let strange: JSONValue = ["field": "weather", "is": "sounds_like", "value": ["hologram": 3]]

  private static func write(_ fields: [String: JSONValue], to ref: EntityRef, on desk: TestDesk) async throws {
    try await desk.workspace.store.write { transaction in _ = try transaction.set(ref, fields) }
  }

  private static func field(_ name: String, of ref: EntityRef, on desk: TestDesk) async throws -> JSONValue? {
    try await desk.workspace.store.read { transaction in
      guard case .record(let record)? = try transaction.state(of: ref, scope: .vault) else { return nil }
      return record.fields[ExactString(name)]?.value
    }
  }

  @Test func shouldLeaveOutAConditionItCannotAskAndKeepIt() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    try await tasks.add("One", [tasks.points: .number(1)])
    try await tasks.add("Five", [tasks.points: .number(5)])
    let view = try await desk.databases.addView("Big", .table, to: tasks.id)
    let points = FilterCondition(.property(tasks.points), .greater, .number(3))
    for (group, titles) in [("all", ["Five"]), ("any", ["Five"])] {
      try await Self.write(["filter": .object([group: [Self.strange, points.stored]])], to: view.ref, on: desk)
      let snapshot = try await desk.snapshot(tasks.id, view)
      #expect(snapshot.rows.map(\.title) == titles && snapshot.view.unknownParts == [.filter] && snapshot.view.filter?.conditions == [points], "\(group)")
    }
    try await Self.write(["filter": ["none": [points.stored]]], to: view.ref, on: desk)
    #expect(try await desk.snapshot(tasks.id, view).rows.count == 2)
    // A new row is made as if only what can be asked were there.
    try await Self.write(["filter": ["all": [Self.strange, points.stored, FilterCondition(.property(tasks.isUrgent), .equals, .flag(true)).stored]]], to: view.ref, on: desk)
    let row = try await desk.databases.addRow(to: tasks.id, in: view)
    #expect(try await desk.cell(tasks.points, in: row) == .number(4))
    #expect(try await desk.cell(tasks.isUrgent, in: row) == .checkbox(true))
    // The owner changes the condition beside it, and then takes all others out.
    let filter = try #require(try await desk.stored(view)?.filter)
    guard case .all(var nodes) = filter else { throw CocoaError(.coderInvalidValue) }
    nodes[1] = .condition(FilterCondition(.property(tasks.points), .less, .number(3)))
    try await desk.databases.setFilter(.all(nodes), of: view)
    #expect(try await Self.field("filter", of: view.ref, on: desk)?["all"]?.arrayValue?.first == Self.strange)
    try await desk.databases.setFilter(.all([nodes[0]]), of: view)
    #expect(try await Self.field("filter", of: view.ref, on: desk) == ["all": [Self.strange]])
    #expect(try await desk.snapshot(tasks.id, view).rows.count == 3)
    try await desk.databases.setFilter(nil, of: view)
    #expect(try await desk.stored(view)?.unknownParts.isEmpty == true)
  }

  @Test func shouldReadAFilterNestedDeeperThanItAllowsWithoutItsDepths() async throws {
    let tasks = try await TaskDatabase.make()
    let view = try await tasks.desk.databases.addView("Deep", .table, to: tasks.id)
    var filter = FilterCondition(.title, .isNotEmpty).stored
    for _ in 0..<20 { filter = ["all": [filter, FilterCondition(.title, .isNotEmpty).stored]] }
    try await Self.write(["filter": filter], to: view.ref, on: tasks.desk)
    let stored = try #require(try await tasks.desk.stored(view))
    #expect(stored.filter?.stored == filter && stored.unknownParts == [.filter] && stored.filter?.conditions.count == FilterNode.maximumDepth - 1)
    try await tasks.desk.databases.setFilter(stored.filter, of: view)
    #expect(try await Self.field("filter", of: view.ref, on: tasks.desk) == filter)
  }

  @Test func shouldKeepSortsColumnsAndCalculationsOfFieldsItDoesNotKnow() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    for title in ["b", "a"] { try await tasks.add(title) }
    let view = try await desk.databases.addView("Plan", .table, to: tasks.id)
    let columns: [JSONValue] = [["field": "title"], ["field": "weather", "width": 80, "shade": "dark"], ["field": tasks.notes.stored, "later": 1]]
    try await Self.write(
      [
        "sorts": [["field": "weather"], ["field": "title", "ignores": ["case"]]], "columns": .array(columns),
        "options": ["calculations": ["weather": "sum", "title": "count_all", "created": "guess"]],
      ], to: view.ref, on: desk)
    let snapshot = try await desk.snapshot(tasks.id, view)
    #expect(snapshot.rows.map(\.title) == ["a", "b"] && snapshot.view.unknownParts == [.sorts, .columns, .calculations])
    #expect(!snapshot.fields.contains { $0.key.isUnknown } && snapshot.fields.prefix(2).map(\.key) == [.title, .property(tasks.notes)])
    #expect(snapshot.calculations[.title] == .number(2) && snapshot.calculations.count == 1)

    let writes = desk.databases
    try await writes.setWidth(300, of: .property(tasks.notes), in: view)
    try await writes.setColumns([.property(tasks.points)], visible: false, of: view)
    try await writes.moveColumn(.property(tasks.notes), to: .before(.title), in: view)
    try await writes.setCalculation(.sum, of: .property(tasks.points), in: view)
    try await writes.setCalculation(nil, of: .title, in: view)
    let kept = try #require(try await Self.field("columns", of: view.ref, on: desk)?.arrayValue)
    #expect(kept.contains(columns[1]) && kept.contains(["field": tasks.notes.stored, "later": 1, "width": 300]))
    #expect(try await Self.field("options", of: view.ref, on: desk)?["calculations"] == ["weather": "sum", "created": "guess", tasks.points.text: "sum"])
    let copy = try #require(try await desk.stored(writes.duplicateView(view)))
    let original = try #require(try await desk.stored(view))
    #expect(copy.sorts == original.sorts && copy.columns == original.columns && copy.options == original.options && copy.unknownParts == original.unknownParts)
    #expect(copy.sorts[1].stored == ["field": "title", "ignores": ["case"]])
  }

  @Test func shouldGroupABoardByWhatItKnowsAndKeepTheRule() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    try await tasks.add("One", [tasks.status: .option(tasks.statuses[1])])
    let view = try await desk.databases.addView("Board", .board, to: tasks.id)
    try await Self.write(["grouping": ["field": "weather", "by": "season"]], to: view.ref, on: desk)
    let snapshot = try await desk.snapshot(tasks.id, view)
    #expect(snapshot.grouping?.field == .property(tasks.status) && snapshot.view.unknownParts == [.grouping] && !snapshot.groups.isEmpty)
    try await desk.databases.setGroups([.option(tasks.statuses[0])], hidden: true, of: view)
    #expect(try await Self.field("grouping", of: view.ref, on: desk) == ["field": "weather", "by": "season", "hidden": [tasks.statuses[0].stored]])
    #expect(try await desk.snapshot(tasks.id, view).grouping?.hidden == [tasks.statuses[0].text])
    try await desk.databases.setLayout(.table, of: view)
    #expect(try await desk.snapshot(tasks.id, view).groups.isEmpty)
    // A span of days it does not know is a month here.
    try await Self.write(["grouping": ["field": "created", "by": "season"]], to: view.ref, on: desk)
    let dated = try await desk.snapshot(tasks.id, view)
    #expect(dated.grouping?.granularity == .month && dated.view.unknownParts == [.grouping])
    #expect(dated.groups.first { !$0.rows.isEmpty }?.key.text.hasPrefix("month:") == true)
  }

  @Test func shouldKeepADateAViewCannotPlaceRowsBy() async throws {
    let tasks = try await TaskDatabase.make()
    let view = try await tasks.desk.databases.addView("Calendar", .calendar, to: tasks.id)
    try await Self.write(["options": ["date": "weather", "scale": "decade"]], to: view.ref, on: tasks.desk)
    try await tasks.desk.databases.setLayout(.timeline, of: view)
    try await tasks.desk.databases.editOptions(of: view) { $0.wrapsCells = true }
    #expect(try await Self.field("options", of: view.ref, on: tasks.desk) == ["date": "weather", "scale": "decade", "wrap": true])
    #expect(try await tasks.desk.stored(view)?.unknownParts == [.dates, .appearance])
    _ = try await tasks.desk.snapshot(tasks.id, view)
  }

  @Test func shouldShowARollupItCannotWorkOutAsUnsupported() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    let related = try await desk.databases.addProperty(PropertyDraft("Related", .relation, config: Self.related(to: tasks.id)), to: tasks.id)
    let one = try await tasks.add("One")
    let two = try await tasks.add("Two", [related: .relation([one])])
    for (name, value) in [("rollup_field", "weather"), ("rollup_function", "guess")] {
      var config = PropertyConfig()
      (config.rollupRelation, config.rollupField) = (related, .title)
      let rollup = try await desk.databases.addProperty(PropertyDraft(name, .rollup, config: config), to: tasks.id)
      try await Self.write(["config": .object(config.members.merging([name: .string(value)]) { $1 })], to: rollup.ref, on: desk)
      let snapshot = try await desk.snapshot(tasks.id)
      #expect(snapshot.rows.first { $0.id == two }?[.property(rollup)] == .unsupported, "\(name)")
      let copy = try await desk.databases.duplicateProperty(rollup)
      #expect(try await desk.stored(copy)?.config.members[name] == .string(value))
    }
  }

  private static func related(to database: PageID) -> PropertyConfig {
    var config = PropertyConfig()
    config.relatedDatabase = database
    return config
  }

  @Test func shouldCopyOptionsWithWhatItDoesNotKnow() async throws {
    let tasks = try await TaskDatabase.make()
    try await Self.write(["color": "ultraviolet", "group": "waiting"], to: tasks.statuses[1].ref, on: tasks.desk)
    let copy = try await tasks.desk.databases.duplicateProperty(tasks.status)
    let options = try await tasks.desk.optionRecords(of: copy)
    #expect(options.map(\.name) == ["To Do", "Doing", "Done"] && options[1].color == .gray && options[1].group == nil)
    #expect(try await Self.field("color", of: options[1].id.ref, on: tasks.desk) == "ultraviolet")
    #expect(try await Self.field("group", of: options[1].id.ref, on: tasks.desk) == "waiting")
    // Merging options renames them in a condition it cannot ask as well.
    let view = try await tasks.desk.databases.addView("Doing", .table, to: tasks.id)
    try await Self.write(["filter": ["not": ["options": [tasks.priorities[0].stored]]]], to: view.ref, on: tasks.desk)
    try await tasks.desk.databases.mergeOptions([tasks.priorities[0]], into: tasks.priorities[1])
    #expect(try await Self.field("filter", of: view.ref, on: tasks.desk) == ["not": ["options": [tasks.priorities[1].stored]]])
  }
}
