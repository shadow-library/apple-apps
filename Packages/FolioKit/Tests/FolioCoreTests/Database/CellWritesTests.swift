import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import FolioCore

@Suite("Database cell writes", TestTimeLimit.standard)
struct CellWritesTests {
  private static let day = DatabaseDay.today

  /// What each type makes of a value: nil where it is refused.
  private static let fits: [(type: PropertyType, given: CellValue, stored: CellValue?)] = [
    (.text, .number(3), .words("3")),
    (.number, .words("1,234.5"), .number(Decimal(string: "1234.5") ?? 0)),
    (.number, .words("12%"), .number(Decimal(string: "0.12") ?? 0)),
    (.number, .words("a dozen"), nil),
    (.number, .number(.nan), nil),
    (.date, .words("2026-03-09"), .day(DatabaseDay.today)),
    (.date, .words("09/03/2026"), nil),
    (.date, .date(DateValue(day.adding(days: 2), minute: 60, end: day)), .date(DateValue(day, end: day.adding(days: 2), endMinute: 60))),
    (.date, .date(DateValue(day, end: day)), .day(day)),
    (.date, .date(DateValue(day, minute: 600, end: day, endMinute: 540)), .date(DateValue(day, minute: 540, end: day, endMinute: 600))),
    (.checkbox, .words("yes"), .checkbox(true)),
    (.checkbox, .words("perhaps"), nil),
    (.checkbox, .number(1), .checkbox(true)),
    (.url, .words(" example.com/a "), .url("https://example.com/a")),
    (.url, .url("mailto:a@b.c"), .url("mailto:a@b.c")),
    (.url, .url("localhost:8080/x"), .url("https://localhost:8080/x")),
    (.url, .url("tel:123"), .url("tel:123")),
    (.url, .url("example.com:80?a"), .url("https://example.com:80?a")),
    (.url, .words("two words"), nil),
    (.url, .words("word"), nil),
    (.email, .words("mailto:a@example.com"), .email("a@example.com")),
    (.email, .words("not an address"), nil),
    (.phone, .words("tel:+49 30 1234"), .phone("+49 30 1234")),
    (.phone, .words("none"), nil),
    (.files, .words("a.pdf"), nil),
  ]

  @Test(arguments: fits.indices)
  func shouldMakeAValueFitItsTypeOrRefuseIt(index: Int) throws {
    let (type, given, stored) = Self.fits[index]
    let property = PropertyRecord(id: .new(), database: .new(), name: "", type: type, rank: .first)
    guard let stored else {
      let error = #expect(throws: FolioError.self) { try CellRules.normalized(given, for: property, options: .empty) }
      #expect(error?.reason == .databaseInvalidValue)
      return
    }
    #expect(try CellRules.normalized(given, for: property, options: .empty) == stored)
  }

  @Test func shouldEmptyACellForAnEmptyValueOfAnyType() throws {
    for type in PropertyType.allCases where !type.isComputed {
      let property = PropertyRecord(id: .new(), database: .new(), name: "", type: type, rank: .first)
      for value in [nil, .words(""), .options([]), .checkbox(false), .files([]), .relation([])] as [CellValue?] {
        #expect(try CellRules.normalized(value, for: property, options: .empty) == nil)
      }
    }
  }

  @Test func shouldRefuseFieldsThatTakeNoValue() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let row = try await tasks.add("One")
    let formula = try await writes.addProperty(PropertyDraft("Sum", .formula), to: tasks.id)
    for field in [FieldKey.created, .edited, .tags, .property(formula)] {
      let error = await #expect(throws: FolioError.self) { try await writes.set(.number(1), of: field, in: [row]) }
      #expect(error?.reason == .databaseComputedField)
    }
    let error = await #expect(throws: FolioError.self) { try await writes.set(.option(.new()), of: .property(tasks.priority), in: [row]) }
    #expect(error?.reason == .databaseUnknownOption)
    let page = try await tasks.desk.addPage("No row")
    let other = await #expect(throws: FolioError.self) { try await writes.set(.words("x"), of: .title, in: [page]) }
    #expect(other?.reason == .databaseNotARow)
  }

  @Test func shouldWriteAllOrNothing() async throws {
    let tasks = try await TaskDatabase.make()
    let row = try await tasks.add("One")
    await #expect(throws: FolioError.self) {
      try await tasks.desk.databases.set([CellEdit(row, .title, .words("Two")), CellEdit(row, .property(tasks.points), .words("many"))])
    }
    #expect(try await tasks.desk.stored(row)?.title == "One")
  }

  @Test func shouldSetManyRowsAndTakeItBackWhereNothingChangedSince() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let rows = [try await tasks.add("One", [tasks.points: .number(1)]), try await tasks.add("Two"), try await tasks.add("Three")]
    let patch = try await writes.set(.number(5), of: .property(tasks.points), in: rows)
    #expect(patch.rows == Set(rows))
    try await writes.set(.number(8), of: .property(tasks.points), in: [rows[2]])
    let redo = try await writes.undo(patch)
    let points = FieldKey.property(tasks.points)
    #expect(try await tasks.desk.snapshot(tasks.id).rows.map { $0[points] } == [.number(1), .empty, .number(8)])
    try await writes.undo(redo)
    #expect(try await tasks.desk.snapshot(tasks.id).rows.map { $0[points] } == [.number(5), .number(5), .number(8)])
  }

  @Test func shouldRefuseALockedRowButNotOnesInALockedDatabase() async throws {
    let tasks = try await TaskDatabase.make()
    let rows = [try await tasks.add("One"), try await tasks.add("Two")]
    try await tasks.desk.workspace.write { _, transaction in for id in [tasks.id, rows[0]] { try PageRecord.edit(id, in: &transaction) { $0.isLocked = true } } }
    let error = await #expect(throws: FolioError.self) { try await tasks.desk.databases.set(.number(1), of: .property(tasks.points), in: rows) }
    #expect(error?.reason == .databaseLocked)
    try await tasks.desk.databases.set(.number(1), of: .property(tasks.points), in: [rows[1]])
    let text = await #expect(throws: FolioError.self) {
      try await tasks.desk.databases.setText("New", of: .property(tasks.priority), in: [rows[1]], locale: Locale(identifier: "en_US"))
    }
    #expect(text?.reason == .databaseLocked, "a new option changes the database")
  }

  @Test func shouldReadTypedWordsByType() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let row = try await tasks.add("One")
    let german = Locale(identifier: "de_DE")
    try await writes.setText("1.234,5", of: .property(tasks.points), in: [row], locale: german)
    #expect(try await tasks.desk.cell(tasks.points, in: row) == .number(Decimal(string: "1234.5") ?? 0))
    try await writes.configureProperty(tasks.points) { $0.numberStyle = .percent }
    try await writes.setText("25", of: .property(tasks.points), in: [row], locale: german)
    #expect(try await tasks.desk.cell(tasks.points, in: row) == .number(Decimal(string: "0.25") ?? 0))
    try await writes.setText("work, Garden", of: .property(tasks.labels), in: [row], locale: german)
    let options = try await tasks.desk.optionRecords(of: tasks.labels)
    #expect(options.map(\.name) == ["Home", "Work", "Garden"])
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == .options([options[1].id, options[2].id]))
    try await writes.setText("  ", of: .property(tasks.labels), in: [row], locale: german)
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == nil)
    let error = await #expect(throws: FolioError.self) { try await writes.setText("soon", of: .property(tasks.due), in: [row], locale: german) }
    #expect(error?.reason == .databaseInvalidValue)
    try await writes.setText("Two\nlines", of: .title, in: [row], locale: german)
    #expect(try await tasks.desk.stored(row)?.title == "Two lines")
  }

  @Test func shouldToggleAnOptionOnOrOffForAllRows() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let (home, work) = (tasks.labelOptions[0], tasks.labelOptions[1])
    let rows = [try await tasks.add("One", [tasks.labels: .options([home])]), try await tasks.add("Two", [tasks.labels: .options([work])])]
    try await writes.toggleOption(work, of: tasks.labels, in: rows)
    #expect(try await tasks.desk.cell(tasks.labels, in: rows[0]) == .options([home, work]))
    try await writes.toggleOption(work, of: tasks.labels, in: rows)
    #expect(try await tasks.desk.cell(tasks.labels, in: rows[0]) == .options([home]))
    #expect(try await tasks.desk.cell(tasks.labels, in: rows[1]) == nil)
    try await writes.toggleOption(tasks.priorities[1], of: tasks.priority, in: rows)
    try await writes.toggleOption(tasks.priorities[2], of: tasks.priority, in: [rows[0]])
    #expect(try await tasks.desk.cell(tasks.priority, in: rows[0]) == .option(tasks.priorities[2]))
    try await writes.toggleOption(tasks.priorities[2], of: tasks.priority, in: [rows[0]])
    #expect(try await tasks.desk.cell(tasks.priority, in: rows[0]) == nil)
    let (option, _) = try await writes.addOption(OptionDraft("New"), to: tasks.labels, choosingItIn: rows)
    #expect(try await tasks.desk.cell(tasks.labels, in: rows[0]) == .options([home, option]))
    let (same, patch) = try await writes.addOption(OptionDraft("NEW"), to: tasks.labels, choosingItIn: rows)
    #expect(same == option && patch.isEmpty)
  }

  @Test func shouldPutAnOptionOnOrOffWhateverEachRowHas() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let (home, work) = (tasks.labelOptions[0], tasks.labelOptions[1])
    let rows = [try await tasks.add("One", [tasks.labels: .options([home])]), try await tasks.add("Two", [tasks.labels: .options([work, home])])]
    func labels() async throws -> [CellValue?] { [try await tasks.desk.cell(tasks.labels, in: rows[0]), try await tasks.desk.cell(tasks.labels, in: rows[1])] }
    try await writes.setOption(work, false, of: tasks.labels, in: rows)
    #expect(try await labels() == [.options([home]), .options([home])], "one row had it")
    #expect(try await writes.setOption(home, true, of: tasks.labels, in: rows).isEmpty, "all rows have it")
    try await writes.setOption(tasks.priorities[0], true, of: tasks.priority, in: rows)
    #expect(try await writes.setOption(tasks.priorities[1], false, of: tasks.priority, in: rows).isEmpty)
    #expect(try await tasks.desk.cell(tasks.priority, in: rows[1]) == .option(tasks.priorities[0]))
  }

  @Test func shouldChangeOnlyOneFileOfWhatEachRowHolds() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let property = try await writes.addProperty(PropertyDraft("Files", .files), to: tasks.id)
    let files = ["a", "b", "c"].map { FileReference(blob: .random(), name: $0, type: "public.data", bytes: 1) }
    let rows = [try await tasks.add("One", [property: .files([files[0], files[1]])]), try await tasks.add("Two", [property: .files([files[1]])]), try await tasks.add("Three")]
    func held() async throws -> [CellValue?] {
      var held = [CellValue?]()
      for row in rows { held.append(try await tasks.desk.cell(property, in: row)) }
      return held
    }
    let patch = try await writes.editFiles(of: property, in: rows) { $0.filter { $0 != files[1] } }
    #expect(try await held() == [.files([files[0]]), nil, nil])
    try await writes.undo(patch)
    try await writes.editFiles(of: property, in: rows) { $0 + [files[2]] }
    #expect(try await held() == [.files(files), .files([files[1], files[2]]), .files([files[2]])])
  }

  @Test func shouldKeepADeletedOptionOfAMultiSelectWhenAnotherIsAdded() async throws {
    let tasks = try await TaskDatabase.make()
    let (home, work) = (tasks.labelOptions[0], tasks.labelOptions[1])
    let row = try await tasks.add("One", [tasks.labels: .options([home])])
    try await tasks.desk.databases.deleteOption(home)
    try await tasks.desk.databases.toggleOption(work, of: tasks.labels, in: [row])
    try await tasks.desk.databases.set(.options([work]), of: .property(tasks.labels), in: [row])
    try await tasks.desk.databases.restoreOption(home)
    #expect(try await tasks.desk.cell(tasks.labels, in: row) == .options([work, home]))
  }

  @Test func shouldTagRowsAndTakeItBack() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    let tags = try await tasks.desk.workspace.write { moment, transaction in
      let tags = ["Home", "Work"].map { TagRecord(id: moment.newID(), name: $0) }
      for tag in tags { try tag.create(in: &transaction) }
      return tags.map(\.id)
    }
    let row = try await tasks.add("One")
    try await writes.setTag(tags[0], true, on: [row])
    let patch = try await writes.setText("work", of: .tags, in: [row], locale: Locale(identifier: "en_US"))
    func shown() async throws -> ComputedValue? { try await tasks.desk.snapshot(tasks.id) { $0.columns = [ViewColumn(.tags)] }.rows.first?[.tags] }
    #expect(try await shown() == .tags([tags[1]]))
    await #expect(throws: FolioError.self) { try await writes.setText("work, garden", of: .tags, in: [row], locale: Locale(identifier: "en_US")) }
    await #expect(throws: FolioError.self) { try await writes.setTag(.new(), true, on: [row]) }
    try await tasks.desk.workspace.write { _, transaction in try TagRecord.remove(tags[0], in: &transaction) }
    try await writes.undo(patch)
    #expect(try await shown() == .empty, "a tag that is gone does not come back")
  }

  @Test func shouldTouchTheEditedTimeOfChangedRowsOnly() async throws {
    let tasks = try await TaskDatabase.make()
    let rows = [try await tasks.add("One"), try await tasks.add("Two")]
    tasks.desk.advance(by: 3600)
    try await tasks.desk.databases.set(.number(1), of: .property(tasks.points), in: [rows[0]])
    try await tasks.desk.databases.moveRows([rows[1]], to: .first, in: tasks.id)
    let first = try #require(try await tasks.desk.stored(rows[0]))
    let second = try #require(try await tasks.desk.stored(rows[1]))
    #expect(first.editedAt - first.createdAt == 3_600_000 && second.editedAt == second.createdAt)
  }
}

@Suite("Database relation writes", TestTimeLimit.standard)
struct RelationWritesTests {
  private struct Pair {
    let desk: TestDesk
    let projects: PageID
    let tasks: PageID
    /// On tasks, holding the links.
    let project: PropertyID
    /// On projects, showing them.
    let items: PropertyID
    let projectRows: [PageID]
    let taskRows: [PageID]

    func links(_ property: PropertyID, in database: PageID) async throws -> [[PageID]] {
      try await desk.snapshot(database).rows.map { row in if case .pages(let pages) = row[.property(property)] { pages } else { [] } }
    }
  }

  private static func make(one: Bool = false) async throws -> Pair {
    let desk = try TestDesk()
    let writes = desk.databases
    let (projects, tasks) = (try await desk.newDatabase("Projects"), try await desk.newDatabase("Tasks"))
    let (near, far) = try await writes.addTwoWayRelation("Project", in: tasks, to: projects, otherName: "Tasks")
    if one { try await writes.configureProperty(near) { $0.limitsToOne = true } }
    var rows = [[PageID](), [PageID]()]
    for number in 0..<3 {
      rows[0].append(try await writes.addRow(to: projects, title: "P\(number)"))
      rows[1].append(try await writes.addRow(to: tasks, title: "T\(number)"))
    }
    return Pair(desk: desk, projects: projects, tasks: tasks, project: near, items: far, projectRows: rows[0], taskRows: rows[1])
  }

  @Test func shouldWriteTheNearSideFromTheFarOne() async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    try await writes.set(.relation([pair.taskRows[2], pair.taskRows[0]]), of: .property(pair.items), in: [pair.projectRows[1]])
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[pair.projectRows[1]], [], [pair.projectRows[1]]])
    #expect(try await pair.desk.cell(pair.items, in: pair.projectRows[1]) == nil, "the far side stores nothing")
    #expect(try await pair.links(pair.items, in: pair.projects) == [[], [pair.taskRows[0], pair.taskRows[2]], []])
    try await writes.set(.relation([pair.taskRows[0]]), of: .property(pair.items), in: [pair.projectRows[1]])
    try await writes.toggleLink(to: pair.projectRows[0], of: pair.project, in: pair.taskRows[0])
    #expect(try await pair.links(pair.items, in: pair.projects) == [[pair.taskRows[0]], [pair.taskRows[0]], []])
    let patch = try await writes.set(nil, of: .property(pair.items), in: pair.projectRows)
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[], [], []])
    try await writes.undo(patch)
    #expect(try await pair.links(pair.items, in: pair.projects) == [[pair.taskRows[0]], [pair.taskRows[0]], []])
  }

  @Test func shouldAddAndTakeOneLinkOfSeveralRowsAndLeaveTheOthers() async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    let (projects, tasks) = (pair.projectRows, pair.taskRows)
    try await writes.set(.relation([projects[0]]), of: .property(pair.project), in: [tasks[0]])
    try await writes.set(.relation([projects[1]]), of: .property(pair.project), in: [tasks[1]])
    try await writes.setLink(to: projects[1], true, of: pair.project, in: tasks)
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[projects[0], projects[1]], [projects[1]], [projects[1]]])
    try await writes.setLink(to: projects[1], false, of: pair.project, in: Array(tasks.prefix(2)))
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[projects[0]], [], [projects[1]]])
    try await writes.setLink(to: tasks[2], true, of: pair.items, in: projects)
    #expect(try await pair.links(pair.items, in: pair.projects) == [[tasks[0], tasks[2]], [tasks[2]], [tasks[2]]], "from the far side")
    let (made, _) = try await writes.addLinkedRow(titled: "P3", of: pair.project, in: tasks)
    #expect(try await pair.links(pair.project, in: pair.tasks).map(\.last) == [made, made, made])
    #expect(try await pair.links(pair.project, in: pair.tasks)[0] == [projects[0], made])
  }

  @Test func shouldTouchNoOtherRowForACopy() async throws {
    let pair = try await Self.make()
    let (writes, pages) = (pair.desk.databases, pair.desk.pages)
    let (projects, tasks) = (pair.projectRows, pair.taskRows)
    try await writes.set(.relation([projects[0]]), of: .property(pair.project), in: tasks)
    let copy = try await pages.duplicate(projects[0], suffix: " copy")
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[projects[0]], [projects[0]], [projects[0]]])
    #expect(try await pair.desk.cell(pair.items, in: copy) == nil)
    let task = try await pages.duplicate(tasks[0], suffix: " copy")
    #expect(try await pair.desk.cell(pair.project, in: task) == .relation([projects[0]]), "a row brings the links it holds itself")
  }

  @Test func shouldTakeAPageThatOnlyKeepsItsCellsForNoRow() async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    let (projects, tasks) = (pair.projectRows, pair.taskRows)
    try await writes.configureProperty(pair.items) { $0.limitsToOne = true }
    try await writes.set(.relation([projects[0]]), of: .property(pair.project), in: [tasks[0]])
    try await pair.desk.pages.move([tasks[0]], to: .workspace)
    try await writes.set(.relation([projects[0]]), of: .property(pair.project), in: [tasks[1]])
    #expect(try await pair.links(pair.items, in: pair.projects)[0] == [tasks[1]])
    #expect(try await pair.desk.cell(pair.project, in: tasks[0]) == .relation([projects[0]]), "it has them again as a row")
  }

  @Test func shouldLeaveTheOnlyLinkToTheOriginalOfACopiedRow() async throws {
    let pair = try await Self.make(one: true)
    let (writes, pages) = (pair.desk.databases, pair.desk.pages)
    let (projects, tasks) = (pair.projectRows, pair.taskRows)
    try await writes.set(.relation([projects[0]]), of: .property(pair.project), in: [tasks[0]])
    let project = try await pages.duplicate(projects[0], suffix: " copy")
    #expect(try await pair.desk.cell(pair.project, in: tasks[0]) == .relation([projects[0]]), "a task has one project")
    let task = try await pages.duplicate(tasks[0], suffix: " copy")
    #expect(try await pair.desk.cell(pair.project, in: task) == .relation([projects[0]]), "a project has many tasks")
    try await writes.configureProperty(pair.items) { $0.limitsToOne = true }
    try await writes.set(.relation([project]), of: .property(pair.project), in: [tasks[1]])
    let other = try await pages.duplicate(tasks[1], suffix: " copy")
    #expect(try await pair.desk.cell(pair.project, in: other) == nil, "nor may a project have two tasks now")
    #expect(try await pair.desk.cell(pair.project, in: tasks[1]) == .relation([project]))
  }

  @Test func shouldKeepOneLinkWhereOneIsAllowed() async throws {
    let pair = try await Self.make(one: true)
    let writes = pair.desk.databases
    try await writes.set(.relation(Array(pair.projectRows.prefix(2))), of: .property(pair.project), in: [pair.taskRows[0]])
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[pair.projectRows[1]], [], []])
    try await writes.set(.relation([pair.taskRows[0], pair.taskRows[1]]), of: .property(pair.items), in: [pair.projectRows[2]])
    #expect(try await pair.links(pair.items, in: pair.projects) == [[], [], [pair.taskRows[0], pair.taskRows[1]]])
    try await writes.configureProperty(pair.items) { $0.limitsToOne = true }
    try await writes.toggleLink(to: pair.projectRows[2], of: pair.project, in: pair.taskRows[2])
    #expect(try await pair.links(pair.items, in: pair.projects) == [[], [], [pair.taskRows[2]]], "the page that may be named once moves over")
  }

  @Test func shouldRefusePagesOfAnotherDatabase() async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    for page in [pair.taskRows[1], .new()] {
      let error = await #expect(throws: FolioError.self) { try await writes.set(.relation([page]), of: .property(pair.project), in: [pair.taskRows[0]]) }
      #expect(error?.reason == .databaseInvalidLink)
    }
  }

  @Test func shouldKeepLinksToTrashedRowsOutOfSightThroughAnEdit() async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    try await writes.set(.relation(Array(pair.projectRows.prefix(2))), of: .property(pair.project), in: [pair.taskRows[0]])
    try await writes.trashRows([pair.projectRows[0]])
    #expect(try await pair.links(pair.project, in: pair.tasks)[0] == [pair.projectRows[1]])
    try await writes.set(.relation([pair.projectRows[2]]), of: .property(pair.project), in: [pair.taskRows[0]])
    try await writes.restoreRows([pair.projectRows[0]])
    #expect(try await Set(pair.links(pair.project, in: pair.tasks)[0]) == [pair.projectRows[0], pair.projectRows[2]])
  }

  @Test func shouldHideLinksWhileTheRelatedDatabaseIsInTheTrash() async throws {
    let pair = try await Self.make()
    try await pair.desk.databases.toggleLink(to: pair.projectRows[0], of: pair.project, in: pair.taskRows[0])
    for (database, other, property) in [(pair.projects, pair.tasks, pair.project), (pair.tasks, pair.projects, pair.items)] {
      try await pair.desk.workspace.write { moment, transaction in try PageRecord.edit(database, in: &transaction) { $0.trashedAt = moment.millis } }
      #expect(try await pair.links(property, in: other)[0].isEmpty)
      try await pair.desk.workspace.write { _, transaction in try PageRecord.edit(database, in: &transaction) { $0.trashedAt = nil } }
      #expect(try await pair.links(property, in: other)[0].count == 1)
    }
  }

  @Test func shouldLeaveTheOtherSideItsLinksWhenOneSideGoes() async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    try await writes.set(.relation([pair.projectRows[0]]), of: .property(pair.project), in: Array(pair.taskRows.prefix(2)))
    try await writes.deleteProperty(pair.project)
    #expect(try await pair.links(pair.items, in: pair.projects) == [[pair.taskRows[0], pair.taskRows[1]], [], []])
    try await writes.set(.relation([pair.taskRows[2]]), of: .property(pair.items), in: [pair.projectRows[0]])
    try await writes.restoreProperty(pair.project)
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[], [], [pair.projectRows[0]]])
    let info = try await pair.desk.workspace.read { try RelationInfo.load(pair.project, in: $0) }
    #expect(info?.nearSide?.id == pair.items && info?.related?.id == pair.projects)
  }

  @Test(arguments: [true, false])
  func shouldDeleteAndRestoreBothSidesTogether(fromNear: Bool) async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    try await writes.set(.relation([pair.projectRows[0]]), of: .property(pair.project), in: Array(pair.taskRows.prefix(2)))
    try await writes.deleteProperty(fromNear ? pair.project : pair.items, withOtherSide: true)
    #expect(try await pair.desk.stored(pair.items) == nil)
    #expect(try await pair.desk.stored(pair.project) == nil)
    try await writes.restoreProperty(fromNear ? pair.project : pair.items)
    #expect(try await pair.links(pair.items, in: pair.projects) == [[pair.taskRows[0], pair.taskRows[1]], [], []])
    #expect(try await pair.links(pair.project, in: pair.tasks) == [[pair.projectRows[0]], [pair.projectRows[0]], []])
    try await writes.toggleLink(to: pair.projectRows[0], of: pair.project, in: pair.taskRows[1])
    #expect(try await pair.links(pair.items, in: pair.projects)[0] == [pair.taskRows[0]])
  }

  @Test func shouldSeparateAndJoinSides() async throws {
    let pair = try await Self.make()
    let writes = pair.desk.databases
    try await writes.toggleLink(to: pair.projectRows[0], of: pair.project, in: pair.taskRows[0])
    try await writes.separateSides(of: pair.items)
    try await writes.toggleLink(to: pair.projectRows[1], of: pair.project, in: pair.taskRows[1])
    #expect(try await pair.links(pair.items, in: pair.projects) == [[pair.taskRows[0]], [], []])
    #expect(try await pair.desk.workspace.read { try RelationInfo.load(pair.project, in: $0)?.farSides.isEmpty } == true)
    let other = try await writes.makeTwoWay(pair.project, otherName: "Tasks")
    #expect(try await pair.desk.stored(other)?.name == "Tasks 2")
    #expect(try await pair.links(other, in: pair.projects) == [[pair.taskRows[0]], [pair.taskRows[1]], []])
    #expect(try await writes.makeTwoWay(pair.project, otherName: "Again") == other)
    #expect(try await writes.makeTwoWay(other, otherName: "Again") == pair.project)
  }

  @Test func shouldRelateADatabaseToItself() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    let (parent, children) = try await desk.databases.addTwoWayRelation("Related", in: database, to: database, otherName: "related")
    #expect(try await desk.stored(children)?.name == "related 2")
    let rows = [try await desk.databases.addRow(to: database, title: "A"), try await desk.databases.addRow(to: database, title: "B")]
    try await desk.databases.toggleLink(to: rows[1], of: children, in: rows[0])
    #expect(try await desk.cell(parent, in: rows[1]) == .relation([rows[0]]))
    let (made, _) = try await desk.databases.addLinkedRow(titled: "C", of: parent, in: rows[0])
    let snapshot = try await desk.snapshot(database)
    #expect(snapshot.rows.map(\.title) == ["A", "B", "C"])
    #expect(snapshot.rows.map { $0[.property(children)] } == [.pages([rows[1]]), .empty, .pages([rows[0]])])
    #expect(snapshot.rows.map { $0[.property(parent)] } == [.pages([made]), .pages([rows[0]]), .empty])
  }

  @Test func shouldLeaveTheFarSideItsLinksWhenTheNearOnePointsElsewhere() async throws {
    let pair = try await Self.make()
    let other = try await pair.desk.newDatabase("Other")
    try await pair.desk.databases.toggleLink(to: pair.projectRows[0], of: pair.project, in: pair.taskRows[0])
    try await pair.desk.databases.configureProperty(pair.project) { $0.relatedDatabase = other }
    #expect(try await pair.links(pair.items, in: pair.projects)[0] == [pair.taskRows[0]])
    #expect(try await pair.links(pair.project, in: pair.tasks)[0].isEmpty, "links into another database are not shown")
  }
}
