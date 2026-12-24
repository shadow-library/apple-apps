import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Database property writes", TestTimeLimit.standard)
struct PropertyWritesTests {
  @Test func shouldAddPropertiesWhereAskedUnderAFreeName() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    let last = try await desk.databases.addProperty(PropertyDraft("Note", .text), to: database)
    try await desk.databases.addProperty(PropertyDraft(" note ", .number), to: database, at: .first)
    try await desk.databases.addProperty(PropertyDraft("NOTE", .date), to: database, at: .before(last))
    #expect(try await desk.workspace.read { try $0.properties(of: database).map(\.name) } == ["note 2", "NOTE 3", "Note"])
  }

  @Test func shouldRefuseATakenEmptyOrLockedName() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    await #expect(throws: FolioError.self) { try await writes.renameProperty(tasks.notes, to: "POINTS") }
    await #expect(throws: FolioError.self) { try await writes.renameProperty(tasks.notes, to: " \n ") }
    try await writes.renameProperty(tasks.notes, to: "notes")
    #expect(try await tasks.desk.stored(tasks.notes)?.name == "notes")
    try await tasks.desk.workspace.write { _, transaction in try PageRecord.edit(tasks.id, in: &transaction) { $0.isLocked = true } }
    let error = await #expect(throws: FolioError.self) { try await writes.renameProperty(tasks.notes, to: "Other") }
    #expect(error?.reason == .databaseLocked)
  }

  @Test func shouldShowANewPropertyInTheViewItIsAddedFrom() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let gallery = try await writes.addView("Cards", .gallery, to: tasks.id)
    let table = try await writes.addView("Table", .table, to: tasks.id)
    let added = try await writes.addProperty(PropertyDraft("Extra", .text), to: tasks.id, in: gallery)
    #expect(try await tasks.desk.snapshot(tasks.id, gallery).columns.last?.key == .property(added))
    let second = try await writes.addProperty(PropertyDraft("Second", .text), to: tasks.id, at: .after(tasks.notes), in: table)
    #expect(try await tasks.desk.snapshot(tasks.id, table).columns.map(\.key).prefix(3) == [.title, .property(tasks.notes), .property(second)])
    #expect(try await tasks.desk.stored(table)?.columns.isEmpty == true, "a table that lists nothing already follows the properties' order")
    #expect(try await tasks.desk.snapshot(tasks.id, gallery).columns.contains { $0.key == .property(second) } == false)
  }

  @Test func shouldKeepValuesThroughATypeChangeAndBack() async throws {
    let tasks = try await TaskDatabase.make()
    let row = try await tasks.add("One", [tasks.notes: .words("12.5")])
    try await tasks.desk.databases.changeType(of: tasks.notes, to: .number)
    #expect(try await tasks.desk.snapshot(tasks.id).rows[0][.property(tasks.notes)] == .number(Decimal(string: "12.5") ?? 0))
    #expect(try await tasks.desk.cell(tasks.notes, in: row) == .words("12.5"))
    try await tasks.desk.databases.changeType(of: tasks.notes, to: .checkbox)
    try await tasks.desk.databases.changeType(of: tasks.notes, to: .text)
    #expect(try await tasks.desk.snapshot(tasks.id).rows[0][.property(tasks.notes)] == .text("12.5"))
  }

  @Test func shouldMakeTheOptionsThatWordsAskFor() async throws {
    let tasks = try await TaskDatabase.make()
    for words in ["Red, blue", "blue", "green", "BLUE"] { try await tasks.add(words, [tasks.notes: .words(words)]) }
    let suggested = try await tasks.desk.workspace.read { try OptionSuggestions.load(for: tasks.notes, as: .multiSelect, in: $0) }
    #expect(suggested?.names == ["BLUE", "green", "Red"] && suggested?.omitted == 0)
    try await tasks.desk.databases.changeType(of: tasks.notes, to: .multiSelect, makingOptions: true)
    let options = try await tasks.desk.optionRecords(of: tasks.notes)
    #expect(options.map(\.name) == ["BLUE", "green", "Red"])
    let rows = try await tasks.desk.snapshot(tasks.id).rows
    #expect(
      rows.map { $0[.property(tasks.notes)] } == [.options([options[2].id, options[0].id]), .options([options[0].id]), .options([options[1].id]), .options([options[0].id])])
  }

  @Test func shouldGiveEveryPartOfANewStatusAnOption() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let statuses = OptionDraft.statuses(todo: "To do", active: "In progress", done: "Done")
    let row = try await tasks.add("One", [tasks.priority: .option(tasks.priorities[1])])
    func parts(_ property: PropertyID) async throws -> [String] {
      try await tasks.desk.optionRecords(of: property).map { "\($0.name): \(($0.group ?? .todo).rawValue)" }
    }
    try await writes.changeType(of: tasks.priority, to: .status, statuses: statuses)
    #expect(try await parts(tasks.priority) == ["Low: todo", "Medium: todo", "High: todo", "In progress: active", "Done: done"])
    let view = try await writes.addView("", .board, to: tasks.id)
    try await writes.setGrouping(GroupingRule(.property(tasks.priority)), of: view)
    try await writes.editOptions(of: view) { $0.groupsByStatus = true }
    for part in StatusGroup.allCases { try await writes.moveRows([row], from: nil, to: .status(part), in: view) }
    try await writes.changeType(of: tasks.priority, to: .select, statuses: statuses)
    try await writes.changeType(of: tasks.priority, to: .status, statuses: statuses)
    #expect(try await parts(tasks.priority).count == 5)
    let known = try await writes.addProperty(PropertyDraft("Stage", .select, options: [OptionDraft("done"), OptionDraft("Now")]), to: tasks.id)
    try await writes.changeType(of: known, to: .status, statuses: statuses)
    #expect(try await parts(known) == ["done: done", "Now: todo", "In progress: active"], "an option of the name goes to its part")
    try await writes.set(.words("DONE"), of: .property(tasks.notes), in: [row])
    try await writes.changeType(of: tasks.notes, to: .status, makingOptions: true, statuses: statuses)
    #expect(try await parts(tasks.notes) == ["DONE: done", "To do: todo", "In progress: active"])
  }

  @Test func shouldMakeOnlyTheMostFrequentOfManyOptions() {
    let cells = (0..<300).flatMap { number in Array(repeating: CellValue.words("Value \(number)"), count: number < 250 ? 1 : 2) }
    let suggested = OptionSuggestions(for: cells, as: .select, .empty)
    #expect(suggested.names.count == OptionSuggestions.maximum && suggested.omitted == 100)
    #expect(suggested.names.contains("Value 299") && suggested.names.contains("Value 250"))
  }

  @Test func shouldDuplicateAPropertyWithItsOwnOptionsAndValues() async throws {
    let tasks = try await TaskDatabase.make()
    let row = try await tasks.add("One", [tasks.labels: .options(tasks.labelOptions)])
    let copy = try await tasks.desk.databases.duplicateProperty(tasks.labels)
    let options = try await tasks.desk.optionRecords(of: copy)
    #expect(options.map(\.name) == ["Home", "Work"] && Set(options.map(\.id)).isDisjoint(with: tasks.labelOptions))
    #expect(try await tasks.desk.cell(copy, in: row) == .options(options.map(\.id)))
    #expect(
      try await tasks.desk.workspace.read { try $0.properties(of: tasks.id).map(\.name) } == ["Notes", "Points", "Priority", "Labels", "Labels 2", "Status", "Due", "Urgent"])
  }

  @Test func shouldBringADeletedPropertyBackWithItsValuesUnderAFreeName() async throws {
    let tasks = try await TaskDatabase.make()
    let row = try await tasks.add("One", [tasks.points: .number(3)])
    try await tasks.desk.databases.deleteProperty(tasks.points)
    #expect(try await tasks.desk.snapshot(tasks.id).field(.property(tasks.points)) == nil)
    try await tasks.desk.databases.addProperty(PropertyDraft("Points", .text), to: tasks.id)
    try await tasks.desk.databases.restoreProperty(tasks.points)
    #expect(try await tasks.desk.stored(tasks.points)?.name == "Points 2")
    #expect(try await tasks.desk.snapshot(tasks.id).rows.first { $0.id == row }?[.property(tasks.points)] == .number(3))
  }

  @Test func shouldReorderOnlyWhatMoves() async throws {
    let tasks = try await TaskDatabase.make()
    let before = try await tasks.desk.workspace.store.pendingChanges(limit: .max).count
    try await tasks.desk.databases.moveProperty(tasks.isUrgent, to: .after(tasks.notes))
    #expect(try await tasks.desk.workspace.store.pendingChanges(limit: .max).count == before + 1)
    try await tasks.desk.databases.moveProperty(tasks.isUrgent, to: .after(tasks.notes))
    try await tasks.desk.databases.moveProperty(tasks.isUrgent, to: .before(tasks.isUrgent))
    #expect(try await tasks.desk.workspace.store.pendingChanges(limit: .max).count == before + 1)
    #expect(try await tasks.desk.workspace.read { try $0.properties(of: tasks.id).map(\.name).prefix(2) } == ["Notes", "Urgent"])
  }
}

@Suite("Database option writes", TestTimeLimit.standard)
struct OptionWritesTests {
  @Test func shouldReuseAnOptionOfTheSameName() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    #expect(try await writes.addOption(OptionDraft(" high"), to: tasks.priority) == tasks.priorities[2])
    let added = try await writes.addOption(OptionDraft("Critical", color: .red), to: tasks.priority)
    #expect(try await tasks.desk.optionRecords(of: tasks.priority).map(\.id) == tasks.priorities + [added])
    let error = await #expect(throws: FolioError.self) { try await writes.addOption(OptionDraft("X"), to: tasks.points) }
    #expect(error?.reason == .databaseUnknownOption)
  }

  @Test func shouldRenameWithoutLosingCellsThatHoldTheOldWords() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let row = try await tasks.add("One", [tasks.notes: .words("Red")])
    try await writes.changeType(of: tasks.notes, to: .select, makingOptions: true)
    let red = try #require(try await tasks.desk.optionRecords(of: tasks.notes).first)
    try await writes.renameOption(red.id, to: "Crimson")
    #expect(try await tasks.desk.cell(tasks.notes, in: row) == .option(red.id))
    #expect(try await tasks.desk.snapshot(tasks.id).rows[0][.property(tasks.notes)] == .options([red.id]))
    let error = await #expect(throws: FolioError.self) { try await writes.renameOption(tasks.priorities[0], to: "HIGH") }
    #expect(error?.reason == .databaseNameTaken)
  }

  @Test func shouldHideADeletedOptionUntilItIsBack() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let row = try await tasks.add("One", [tasks.labels: .options(tasks.labelOptions)])
    try await writes.deleteOption(tasks.labelOptions[0])
    #expect(try await tasks.desk.snapshot(tasks.id).rows[0][.property(tasks.labels)] == .options([tasks.labelOptions[1]]))
    try await writes.addOption(OptionDraft("Home"), to: tasks.labels)
    try await writes.restoreOption(tasks.labelOptions[0])
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == .options(tasks.labelOptions))
    #expect(try await tasks.desk.optionRecords(of: tasks.labels).map(\.name).sorted() == ["Home", "Home 2", "Work"])
  }

  @Test func shouldMergeOptionsEverywhereTheyAreNamed() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let both = try await tasks.add("Both", [tasks.labels: .options(tasks.labelOptions)])
    let trashed = try await tasks.add("Trashed", [tasks.labels: .options([tasks.labelOptions[0]])])
    try await writes.trashRows([trashed])
    let view = try await writes.addView("Board", .board, to: tasks.id)
    try await writes.setFilter(.any([.condition(FilterCondition(.property(tasks.labels), .contains, .options(tasks.labelOptions)))]), of: view)
    try await writes.setGrouping(GroupingRule(.property(tasks.labels), hidden: [tasks.labelOptions[0].text, "none"]), of: view)
    try await writes.mergeOptions([tasks.labelOptions[0]], into: tasks.labelOptions[1])
    let work = tasks.labelOptions[1]
    #expect(try await tasks.desk.cell(tasks.labels, in: both) == .options([work]))
    #expect(try await tasks.desk.cell(tasks.labels, in: trashed) == .options([work]))
    let changed = try #require(try await tasks.desk.stored(view))
    #expect(changed.filter?.conditions.map(\.operand) == [.options([work])] && changed.grouping?.hidden == ["none"])
    #expect(try await tasks.desk.optionRecords(of: tasks.labels).map(\.id) == [work])
  }

  @Test func shouldKeepStatusPartsAndOrder() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    #expect(try await tasks.desk.optionRecords(of: tasks.status).map(\.group) == [.todo, .active, .done])
    let blocked = try await writes.addOption(OptionDraft("Blocked"), to: tasks.status)
    try await writes.setStatusGroup(.active, of: blocked)
    try await writes.recolorOption(blocked, .red)
    try await writes.moveOption(blocked, to: .before(tasks.statuses[2]))
    let options = try await tasks.desk.optionRecords(of: tasks.status)
    #expect(options.map(\.name) == ["To Do", "Doing", "Blocked", "Done"] && options[2].color == .red && options[2].group == .active)
  }
}
