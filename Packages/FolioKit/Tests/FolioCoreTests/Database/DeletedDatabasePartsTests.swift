import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Deleted parts of a database", TestTimeLimit.standard)
struct DeletedDatabasePartsTests {
  @Test func shouldListWhatWasDeletedLastDeletedFirst() async throws {
    let tasks = try await TaskDatabase.make()
    let (desk, writes) = (tasks.desk, tasks.desk.databases)
    let (board, table) = (try await writes.addView("Board", .board, to: tasks.id), try await writes.addView("Table", .table, to: tasks.id))
    #expect(try await desk.deleted(tasks.id).isEmpty)
    let start = desk.now
    try await writes.deleteProperty(tasks.points)
    desk.advance(by: 60)
    try await writes.deleteOption(tasks.labelOptions[1])
    desk.advance(by: 60)
    try await writes.deleteView(board)
    let items = try await desk.deleted(tasks.id)
    #expect(items.map(\.part.name) == ["Board", "Work", "Points"])
    #expect(items.map(\.deletedAt) == [120, 60, 0].map { start.addingTimeInterval($0) })
    #expect(items.map(\.id) == [board.ref, tasks.labelOptions[1].ref, tasks.points.ref])
    #expect(items.map(\.rows) == [nil, 0, 0])
    #expect(items.allSatisfy { $0.otherSide == nil })
    guard case .option(let option, let property) = items[1].part else {
      Issue.record("an option names its property")
      return
    }
    #expect(option.color == .brown && property.id == tasks.labels)
    let page = try await desk.addPage("Text")
    #expect(try await desk.deleted(table: page) == nil)
    try await writes.restoreView(board)
    try await writes.restoreOption(tasks.labelOptions[1])
    try await writes.restoreProperty(tasks.points)
    #expect(try await desk.deleted(tasks.id).isEmpty)
    #expect(try await desk.snapshot(tasks.id).views.map(\.id) == [board, table])
  }

  @Test func shouldCountTheRowsThatHoldSomething() async throws {
    let tasks = try await TaskDatabase.make()
    let (desk, writes) = (tasks.desk, tasks.desk.databases)
    let (home, work) = (tasks.labelOptions[0], tasks.labelOptions[1])
    try await tasks.add("One", [tasks.points: .number(0), tasks.isUrgent: .checkbox(true), tasks.labels: .options([home, work]), tasks.priority: .option(tasks.priorities[0])])
    let second = try await tasks.add("Two", [tasks.points: .number(2), tasks.isUrgent: .checkbox(true), tasks.labels: .options([home])])
    let trashed = try await tasks.add("Three", [tasks.points: .number(3), tasks.labels: .options([home])])
    try await writes.trashRows([trashed])
    try await writes.set(.checkbox(false), of: .property(tasks.isUrgent), in: [second])
    let sum = try await writes.addProperty(PropertyDraft("Sum", .formula), to: tasks.id)
    for option in [home, work, tasks.priorities[0]] { try await writes.deleteOption(option) }
    for property in [tasks.points, tasks.isUrgent, tasks.due, sum, tasks.priority] { try await writes.deleteProperty(property) }
    let items = try await desk.deleted(tasks.id)
    #expect(items.map(\.part.name) == ["Priority", "Sum", "Due", "Urgent", "Points", "Work", "Home"], "the deleted option of a deleted property is left out")
    #expect(items.map(\.rows) == [0, nil, 0, 1, 2, 1, 2], "a value that is not shown and a row in the trash do not count")
    try await writes.changeType(of: tasks.labels, to: .text)
    #expect(try await desk.deleted(tasks.id).map(\.part.name) == ["Priority", "Sum", "Due", "Urgent", "Points"], "a text has no options to bring back")
    try await writes.restoreProperty(tasks.priority)
    #expect(try await desk.deleted(tasks.id).map(\.part.name) == ["Sum", "Due", "Urgent", "Points", "Low"])
  }

  @Test func shouldCountTheNamesThatATextMadeOfASelectShows() async throws {
    let tasks = try await TaskDatabase.make()
    let (desk, writes, priority) = (tasks.desk, tasks.desk.databases, FieldKey.property(tasks.priority))
    for option in tasks.priorities.prefix(2) { try await tasks.add("Row", [tasks.priority: .option(option)]) }
    try await writes.deleteOption(tasks.priorities[1])
    try await writes.changeType(of: tasks.priority, to: .text)
    try await writes.deleteProperty(tasks.priority)
    #expect(try await desk.deleted(tasks.id).map(\.rows) == [1])
    try await writes.restoreProperty(tasks.priority)
    #expect(try await desk.snapshot(tasks.id).rows.map { $0[priority] } == [.text("Low"), .empty])
  }

  @Test func shouldCountWordsThatNameADeletedOptionOnlyWhileNoOtherHasTheName() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    try await tasks.add("One", [tasks.notes: .words("Red, Blue")])
    try await writes.changeType(of: tasks.notes, to: .multiSelect, makingOptions: true)
    let red = try #require(try await tasks.desk.optionRecords(of: tasks.notes).first { $0.name == "Red" })
    try await writes.deleteOption(red.id)
    #expect(try await tasks.desk.deleted(tasks.id).map(\.rows) == [1])
    try await writes.addOption(OptionDraft("Red"), to: tasks.notes)
    #expect(try await tasks.desk.deleted(tasks.id).map(\.rows) == [0])
    #expect(try await writes.restoreOption(red.id).name == "Red 2")
  }

  @Test func shouldBringBackCellsOptionsColumnsAndRules() async throws {
    let tasks = try await TaskDatabase.make()
    let (desk, writes) = (tasks.desk, tasks.desk.databases)
    let labels = FieldKey.property(tasks.labels)
    let row = try await tasks.add("One", [tasks.labels: .options([tasks.labelOptions[0]])])
    try await tasks.add("Two")
    let view = try await writes.addView("Mine", .table, to: tasks.id)
    try await writes.moveColumn(labels, to: .first, in: view)
    try await writes.setWidth(250, of: labels, in: view)
    try await writes.setFilter(.all([.condition(FilterCondition(labels, .isNotEmpty))]), of: view)
    try await writes.setSorts([SortRule(labels)], of: view)
    try await writes.setGrouping(GroupingRule(labels), of: view)
    try await writes.setCalculation(.countValues, of: labels, in: view)
    let before = try await desk.snapshot(tasks.id, view)
    #expect(before.rows.map(\.id) == [row])
    try await writes.deleteProperty(tasks.labels)
    #expect(try await desk.snapshot(tasks.id, view).columns.contains { $0.key == labels } == false)
    try await writes.renameView(view, to: "Still Mine")
    try await writes.moveColumn(.property(tasks.due), to: .last, in: view)
    let restored = try await writes.restoreProperty(tasks.labels, withOtherSide: true)
    #expect(restored.map(\.id) == [tasks.labels])
    let after = try await desk.snapshot(tasks.id, view)
    #expect(after.rows.map(\.id) == [row] && after.rows[0][labels] == .options([tasks.labelOptions[0]]))
    #expect(after.columns.first == before.columns.first && after.columns.first?.key == labels && after.columns.first?.width == 250)
    #expect(after.view.filter == before.view.filter && after.view.sorts == before.view.sorts && after.view.grouping == before.view.grouping)
    #expect(after.view.options.calculations == before.view.options.calculations)
    #expect(try await desk.optionRecords(of: tasks.labels).map(\.id) == tasks.labelOptions)
  }

  @Test func shouldNameAPropertyThatComesBackUnlikeTheOthers() async throws {
    let tasks = try await TaskDatabase.make()
    let writes = tasks.desk.databases
    try await writes.deleteProperty(tasks.points)
    try await writes.addProperty(PropertyDraft("points", .text), to: tasks.id)
    #expect(try await writes.restoreProperty(tasks.points).map(\.name) == ["Points 2"])
    #expect(try await writes.restoreProperty(tasks.points).map(\.name) == ["Points 2"], "one that is back already stays as it is")
  }

  @Test func shouldLeaveOutWhatWasDeletedForGoodAndSayWhatIsLocked() async throws {
    let tasks = try await TaskDatabase.make()
    let (desk, writes) = (tasks.desk, tasks.desk.databases)
    for property in [tasks.points, tasks.due] { try await writes.deleteProperty(property) }
    try await desk.workspace.write { _, transaction in try PropertyRecord.purge(tasks.due.ref, in: &transaction) }
    #expect(try await desk.deleted(tasks.id).map(\.part.name) == ["Points"])
    try await desk.workspace.write { _, transaction in try PageRecord.edit(tasks.id, in: &transaction) { $0.isLocked = true } }
    let error = await #expect(throws: FolioError.self) { try await writes.restoreProperty(tasks.points) }
    #expect(error?.reason == .databaseLocked)
    #expect(try await desk.deleted(tasks.id).map(\.part.name) == ["Points"], "a locked database still says what was deleted")
  }

  @Test func shouldNotDateWhatABackupBroughtBack() async throws {
    let tasks = try await TaskDatabase.make()
    for property in [tasks.points, tasks.due] { try await tasks.desk.databases.deleteProperty(property) }
    let folder = try ArchiveFolder()
    let backup = try await BackupExporter(tasks.desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup"))
    let new = try TestDesk(seed: 2)
    _ = try await BackupRestorer(new.workspace).restoreExactly(from: backup.url)
    try await new.databases.deleteProperty(tasks.isUrgent)
    let items = try await new.deleted(tasks.id)
    #expect(items.map(\.part.name) == ["Urgent", "Due", "Points"])
    #expect(items.map(\.deletedAt) == [new.now, nil, nil])
    #expect(try await new.databases.restoreProperty(tasks.points).map(\.name) == ["Points"])
  }
}

@Suite("Deleted relations of a database", TestTimeLimit.standard)
struct DeletedRelationsTests {
  private struct Pair {
    let desk: TestDesk
    let tasks: PageID
    let projects: PageID
    /// On tasks, holding the links.
    let project: PropertyID
    /// On projects, showing them.
    let items: PropertyID

    var writes: DatabaseWrites { desk.databases }

    func isTwoWay() async throws -> Bool {
      try await desk.workspace.read { reads in
        guard let project = try reads.property(project), let items = try reads.property(items) else { return false }
        return try reads.nearSide(of: project)?.id == items.id || reads.nearSide(of: items)?.id == project.id
      }
    }
  }

  private static func make() async throws -> Pair {
    let desk = try TestDesk()
    let (projects, tasks) = (try await desk.newDatabase("Projects"), try await desk.newDatabase("Tasks"))
    let (near, far) = try await desk.databases.addTwoWayRelation("Project", in: tasks, to: projects, otherName: "Items")
    let row = try await desk.databases.addRow(to: projects, title: "P")
    for number in 0..<2 { try await desk.databases.addRow(to: tasks, title: "T\(number)", cells: [near: .relation([row])]) }
    return Pair(desk: desk, tasks: tasks, projects: projects, project: near, items: far)
  }

  @Test(arguments: [true, false], [true, false])
  func shouldBringBothSidesBackFromEither(deletingNear: Bool, restoringNear: Bool) async throws {
    let pair = try await Self.make()
    try await pair.writes.deleteProperty(deletingNear ? pair.project : pair.items, withOtherSide: true)
    let (task, project) = (try await pair.desk.deleted(pair.tasks), try await pair.desk.deleted(pair.projects))
    #expect(task.map(\.id) == [pair.project.ref] && task.first?.otherSide?.property.id == pair.items && task.first?.otherSide?.database.title == "Projects")
    #expect(project.map(\.id) == [pair.items.ref] && project.first?.otherSide?.property.id == pair.project && project.first?.otherSide?.database.title == "Tasks")
    #expect(task.first?.rows == 2 && project.first?.rows == 1)
    let restored = try await pair.writes.restoreProperty(restoringNear ? pair.project : pair.items, withOtherSide: true)
    #expect(restored.map(\.id) == (restoringNear ? [pair.project, pair.items] : [pair.items, pair.project]))
    #expect(try await pair.isTwoWay())
    for database in [pair.tasks, pair.projects] { #expect(try await pair.desk.deleted(database).isEmpty) }
    let rows = try await pair.desk.snapshot(pair.tasks).rows
    #expect(rows.allSatisfy { if case .pages(let pages) = $0[.property(pair.project)] { pages.count == 1 } else { false } })
  }

  @Test func shouldBringBackOneSideAloneWhileTheOtherIsThere() async throws {
    let pair = try await Self.make()
    try await pair.writes.deleteProperty(pair.items)
    #expect(try await pair.desk.deleted(pair.projects).map(\.rows) == [1])
    #expect(try await pair.desk.deleted(pair.projects).first?.otherSide == nil)
    #expect(try await pair.writes.restoreProperty(pair.items, withOtherSide: true).map(\.id) == [pair.items])
    #expect(try await pair.isTwoWay())
    try await pair.writes.deleteProperty(pair.project)
    #expect(try await pair.desk.deleted(pair.tasks).map(\.rows) == [2], "counted from the side that holds the links now")
    #expect(try await pair.writes.restoreProperty(pair.project, withOtherSide: true).map(\.id) == [pair.project])
    #expect(try await pair.isTwoWay())
  }

  @Test func shouldCountOnlyLinksThatShowOnceTheyAreBack() async throws {
    let pair = try await Self.make()
    let (target, sources) = (try await pair.desk.snapshot(pair.projects).rows.map(\.id), try await pair.desk.snapshot(pair.tasks).rows.map(\.id))
    try await pair.writes.deleteProperty(pair.project, withOtherSide: true)
    func rows(_ database: PageID) async throws -> [Int?] { try await pair.desk.deleted(database).map(\.rows) }
    try await pair.desk.pages.trash(target)
    #expect(try await rows(pair.tasks) == [0], "both link to a page in the trash")
    try await pair.desk.pages.restore(target)
    try await pair.desk.pages.trash([sources[0]])
    #expect(try await rows(pair.tasks) == [1])
    #expect(try await rows(pair.projects) == [1])
    try await pair.desk.pages.trash([sources[1]])
    #expect(try await rows(pair.projects) == [0], "only rows in the trash link to it")
  }

  @Test func shouldCountTheNamesThatATextMadeOfARelationShows() async throws {
    let pair = try await Self.make()
    let target = try await pair.desk.snapshot(pair.projects).rows.map(\.id)
    try await pair.writes.changeType(of: pair.project, to: .text)
    try await pair.writes.deleteProperty(pair.project)
    #expect(try await pair.desk.deleted(pair.tasks).map(\.rows) == [2])
    try await pair.desk.pages.trash(target)
    #expect(try await pair.desk.deleted(pair.tasks).map(\.rows) == [0])
    try await pair.desk.pages.restore(target)
    try await pair.writes.restoreProperty(pair.project)
    #expect(try await pair.desk.snapshot(pair.tasks).rows.map { $0[.property(pair.project)] } == [.text("P"), .text("P")])
  }

  @Test func shouldLeaveASideThatWasDeletedBeforeAloneUnlessAsked() async throws {
    let pair = try await Self.make()
    try await pair.writes.deleteProperty(pair.items)
    try await pair.writes.deleteProperty(pair.project)
    #expect(try await pair.writes.restoreProperty(pair.project).map(\.id) == [pair.project])
    #expect(try await pair.desk.deleted(pair.projects).map(\.id) == [pair.items.ref])
    try await pair.writes.deleteProperty(pair.project)
    #expect(try await pair.desk.deleted(pair.tasks).first?.otherSide?.property.id == pair.items)
    #expect(try await pair.writes.restoreProperty(pair.project, withOtherSide: true).count == 2)
    #expect(try await pair.isTwoWay())
  }

  @Test func shouldSayWhenTheOtherDatabaseIsLockedAndForgetOneThatIsGone() async throws {
    let pair = try await Self.make()
    try await pair.writes.deleteProperty(pair.project, withOtherSide: true)
    try await pair.desk.workspace.write { _, transaction in try PageRecord.edit(pair.projects, in: &transaction) { $0.isLocked = true } }
    #expect(try await pair.desk.deleted(pair.tasks).first?.otherSide?.isLocked == true)
    let error = await #expect(throws: FolioError.self) { try await pair.writes.restoreProperty(pair.project, withOtherSide: true) }
    #expect(error?.reason == .databaseLocked)
    #expect(try await pair.desk.stored(pair.project) == nil, "both or neither")
    try await pair.desk.pages.trash([pair.projects])
    try await pair.desk.pages.deleteForever([pair.projects])
    let items = try await pair.desk.deleted(pair.tasks)
    #expect(items.map(\.id) == [pair.project.ref] && items.first?.otherSide == nil)
    #expect(try await pair.writes.restoreProperty(pair.project, withOtherSide: true).map(\.id) == [pair.project])
  }

  @Test func shouldListARelationInsideOneDatabaseOnce() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    let writes = desk.databases
    let (parent, children) = try await writes.addTwoWayRelation("Parent", in: database, to: database, otherName: "Children")
    let first = try await writes.addRow(to: database, title: "A")
    try await writes.addRow(to: database, title: "B", cells: [parent: .relation([first])])
    for (deleted, other) in [(parent, children), (children, parent)] {
      try await writes.deleteProperty(deleted, withOtherSide: true)
      let items = try await desk.deleted(database)
      #expect(items.map(\.id) == [deleted.ref] && items.first?.otherSide?.property.id == other && items.first?.rows == 1, "the side the owner deleted stands for both")
      #expect(try await writes.restoreProperty(deleted, withOtherSide: true).map(\.id) == [deleted, other])
      #expect(try await desk.deleted(database).isEmpty)
    }
    try await writes.deleteProperty(children)
    desk.advance(by: 60)
    #expect(try await desk.deleted(database).map(\.id) == [children.ref])
    try await writes.deleteProperty(parent)
    #expect(try await desk.deleted(database).map(\.id) == [parent.ref])
  }

  @Test func shouldKeepTheNamesOfTwoSidesApart() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    let writes = desk.databases
    let (near, far) = try await writes.addTwoWayRelation("Next", in: database, to: database, otherName: "Before")
    try await writes.deleteProperty(far)
    try await writes.renameProperty(near, to: "Before")
    try await writes.deleteProperty(near)
    #expect(try await writes.restoreProperty(near, withOtherSide: true).map(\.name) == ["Before", "Before 2"])
    #expect(try await desk.workspace.read { try $0.properties(of: database).map(\.name) }.sorted() == ["Before", "Before 2"])
  }

  @Test func shouldBringBackTheSideDeletedLastOfSeveral() async throws {
    let pair = try await Self.make()
    try await pair.writes.deleteProperty(pair.items)
    pair.desk.advance(by: 60)
    let second = try await pair.writes.makeTwoWay(pair.project, otherName: "Work")
    try await pair.writes.deleteProperty(second)
    try await pair.writes.deleteProperty(pair.project)
    #expect(try await pair.desk.deleted(pair.tasks).first?.otherSide?.property.id == second)
    #expect(try await pair.desk.deleted(pair.projects).map(\.id) == [second.ref, pair.items.ref])
    #expect(try await pair.writes.restoreProperty(pair.project, withOtherSide: true).map(\.id) == [pair.project, second])
    #expect(try await pair.desk.deleted(pair.projects).map(\.rows) == [1])
  }
}

@Suite("Deleted parts of a database on two devices", TestTimeLimit.standard)
struct DeletedDatabasePartsSyncTests {
  @Test func shouldFollowWhatAnotherDeviceDeletesRestoresAndPurges() async throws {
    let tasks = try await TaskDatabase.make()
    let (first, second) = (tasks.desk, try TestDesk(seed: 2))
    try await first.send(to: second)
    var seen = second.workspace.observe(DeletedDatabaseParts.kinds) { try DeletedDatabaseParts.load(of: tasks.id, in: $0)?.items.map(\.part.name) }.makeAsyncIterator()
    #expect(try await seen.next() == [])
    try await first.databases.deleteProperty(tasks.points)
    try await first.send(to: second)
    #expect(try await seen.next() == ["Points"])
    let made = try await first.databases.addProperty(PropertyDraft("Never seen", .text), to: tasks.id)
    try await first.databases.deleteProperty(made)
    try await first.send(to: second)
    #expect(try await seen.next() == ["Never seen", "Points"], "one that arrives deleted")
    try await first.databases.restoreProperty(tasks.points)
    try await first.send(to: second)
    #expect(try await seen.next() == ["Never seen"])
    try await first.workspace.write { _, transaction in try PropertyRecord.purge(made.ref, in: &transaction) }
    try await first.send(to: second)
    #expect(try await seen.next() == [])
  }

  @Test func shouldRestoreWhatTheOtherDeviceRestoredToo() async throws {
    let tasks = try await TaskDatabase.make()
    let (first, second) = (tasks.desk, try TestDesk(seed: 2))
    let row = try await tasks.add("One", [tasks.points: .number(4)])
    try await first.databases.deleteProperty(tasks.points)
    try await first.exchange(with: second)
    for desk in [first, second] { try await desk.databases.restoreProperty(tasks.points, withOtherSide: true) }
    try await first.exchange(with: second)
    for desk in [first, second] {
      #expect(try await desk.deleted(tasks.id).isEmpty)
      #expect(try await desk.snapshot(tasks.id).rows.first { $0.id == row }?[.property(tasks.points)] == .number(4))
    }
  }

  @Test func shouldOfferBothViewsWhenTwoDevicesDeleteOneEach() async throws {
    let tasks = try await TaskDatabase.make()
    let (first, second) = (tasks.desk, try TestDesk(seed: 2))
    let views = [try await first.databases.addView("Table", .table, to: tasks.id), try await first.databases.addView("Board", .board, to: tasks.id)]
    try await first.send(to: second)
    try await first.databases.deleteView(views[0])
    second.advance(by: 60)
    try await second.databases.deleteView(views[1])
    try await first.exchange(with: second)
    for desk in [first, second] {
      let shown = try await desk.snapshot(tasks.id)
      #expect(shown.views.isEmpty && shown.layout == .table, "a table stands in for the views")
      #expect(try await desk.deleted(tasks.id).map(\.part.name) == ["Board", "Table"])
    }
    try await first.databases.restoreView(views[1])
    try await first.send(to: second)
    for desk in [first, second] {
      #expect(try await desk.snapshot(tasks.id).view.id == views[1])
      #expect(try await desk.deleted(tasks.id).map(\.part.name) == ["Table"])
    }
  }
}

extension TestDesk {
  fileprivate func deleted(_ database: PageID) async throws -> [DeletedDatabaseParts.Item] { try await deleted(table: database)?.items ?? [] }

  fileprivate func deleted(table database: PageID) async throws -> DeletedDatabaseParts? {
    try await workspace.read { try DeletedDatabaseParts.load(of: database, in: $0) }
  }
}
