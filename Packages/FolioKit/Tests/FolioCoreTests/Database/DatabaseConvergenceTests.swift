import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Databases on two devices", TestTimeLimit.property)
struct DatabaseConvergenceTests {
  private static func pair() async throws -> (here: TaskDatabase, there: TaskDatabase) {
    let here = try await TaskDatabase.make()
    let other = try TestDesk(seed: 2)
    try await here.desk.send(to: other)
    let there = TaskDatabase(
      desk: other, id: here.id, notes: here.notes, points: here.points, priority: here.priority, labels: here.labels, status: here.status, due: here.due, isUrgent: here.isUrgent,
      priorities: here.priorities, labelOptions: here.labelOptions, statuses: here.statuses)
    return (here, there)
  }

  private static func share(_ here: TaskDatabase, _ there: TaskDatabase) async throws {
    here.desk.advance(by: 1)
    there.desk.advance(by: 1)
    try await here.desk.exchange(with: there.desk)
  }

  @Test func shouldKeepEditsOfDifferentCellsAndTheLaterOfOne() async throws {
    let (here, there) = try await Self.pair()
    let row = try await here.add("One")
    try await Self.share(here, there)
    try await here.desk.databases.set([CellEdit(row, .property(here.points), .number(1)), CellEdit(row, .property(here.notes), .words("here"))])
    there.desk.advance(by: 5)
    try await there.desk.databases.set([CellEdit(row, .property(here.points), .number(2)), CellEdit(row, .property(here.priority), .option(here.priorities[1]))])
    try await Self.share(here, there)
    for tasks in [here, there] {
      let cells = try await tasks.desk.workspace.read { try $0.cells(of: row) }
      #expect(cells[here.points] == .number(2) && cells[here.notes] == .words("here") && cells[here.priority] == .option(here.priorities[1]))
    }
  }

  @Test func shouldKeepBothDevicesOptionsAndViews() async throws {
    let (here, there) = try await Self.pair()
    let view = try await here.desk.databases.addView("Shared", .table, to: here.id)
    try await Self.share(here, there)
    let mine = try await here.desk.databases.addOption(OptionDraft("Urgent"), to: here.priority)
    let theirs = try await there.desk.databases.addOption(OptionDraft("Later"), to: here.priority)
    try await here.desk.databases.renameOption(here.priorities[0], to: "Lowest")
    try await there.desk.databases.recolorOption(here.priorities[0], .pink)
    try await here.desk.databases.setSorts([SortRule(.title)], of: view)
    try await there.desk.databases.setFilter(.condition(FilterCondition(.title, .isNotEmpty)), of: view)
    let (first, second) = (try await here.desk.databases.addView("Mine", .board, to: here.id), try await there.desk.databases.addView("Theirs", .list, to: here.id))
    try await Self.share(here, there)
    for tasks in [here, there] {
      let options = try await tasks.desk.optionRecords(of: here.priority)
      #expect(Set(options.map(\.id)) == Set(here.priorities + [mine, theirs]) && options[0].name == "Lowest" && options[0].color == .pink)
      let shared = try #require(try await tasks.desk.stored(view))
      #expect(shared.sorts == [SortRule(.title)] && shared.filter != nil)
      #expect(try await Set(tasks.desk.snapshot(here.id).views.map(\.id)) == [view, first, second])
    }
  }

  @Test func shouldStandInWhenEachDeviceDeletesTheOthersLastView() async throws {
    let (here, there) = try await Self.pair()
    let views = [try await here.desk.databases.addView("A", .table, to: here.id), try await here.desk.databases.addView("B", .list, to: here.id)]
    try await Self.share(here, there)
    try await here.desk.databases.deleteView(views[0])
    try await there.desk.databases.deleteView(views[1])
    try await Self.share(here, there)
    let snapshot = try await here.desk.snapshot(here.id)
    #expect(snapshot.views.isEmpty && snapshot.layout == .table)
    #expect(try await there.desk.snapshot(here.id).view == snapshot.view)
  }

  @Test func shouldKeepOneRelationWhenBothDevicesMakeItTwoWay() async throws {
    let (here, there) = try await Self.pair()
    let related = try await here.desk.newDatabase("Related")
    var draft = PropertyDraft("Link", .relation)
    draft.config.relatedDatabase = related
    let link = try await here.desk.databases.addProperty(draft, to: here.id)
    let (row, target) = (try await here.add("One"), try await here.desk.databases.addRow(to: related, title: "Target"))
    try await here.desk.databases.toggleLink(to: target, of: link, in: row)
    try await Self.share(here, there)
    let sides = [try await here.desk.databases.makeTwoWay(link, otherName: "Back"), try await there.desk.databases.makeTwoWay(link, otherName: "Back")]
    try await Self.share(here, there)
    for tasks in [here, there] {
      let snapshot = try await tasks.desk.snapshot(related)
      for side in sides { #expect(snapshot.rows[0][.property(side)] == .pages([row])) }
    }
    try await here.desk.databases.deleteProperty(sides[0])
    try await there.desk.databases.deleteProperty(link)
    try await Self.share(here, there)
    for tasks in [here, there] { #expect(try await tasks.desk.snapshot(related).rows[0][.property(sides[1])] == .pages([row])) }
  }

  @Test(arguments: 1...8)
  func shouldAgreeAfterAnyEdits(seed: Int) async throws {
    let (here, there) = try await Self.pair()
    var random = DatabaseRandom(seed: UInt64(seed))
    let (parent, children) = try await here.desk.databases.addTwoWayRelation("Parent", in: here.id, to: here.id, otherName: "Children")
    let view = try await here.desk.databases.addView("Board", .board, to: here.id)
    for number in 0..<5 { try await here.add("Row \(number)") }
    try await Self.share(here, there)
    var patches = [RowPatch]()
    for _ in 0..<60 {
      let tasks = Bool.random(using: &random) ? here : there
      tasks.desk.advance(by: Double.random(in: 0...2, using: &random))
      do {
        if let patch = try await Self.edit(tasks, parent, children, view, &random) { patches.append(patch) }
        if Int.random(in: 0..<8, using: &random) == 0, let patch = patches.randomElement(using: &random) { try await tasks.desk.databases.undo(patch) }
      } catch let error as FolioError {
        #expect(error.reason.rawValue.hasPrefix("folio.database."), "\(error)")
      }
      if Int.random(in: 0..<10, using: &random) == 0 { try await Self.share(here, there) }
    }
    for _ in 0..<2 { try await Self.share(here, there) }
    let context = here.desk.databaseContext()
    for shown in [nil, view] as [ViewID?] {
      let mine = try await here.desk.workspace.read { try DatabaseSnapshot.load(here.id, view: shown, context: context, in: $0) }
      let theirs = try await there.desk.workspace.read { try DatabaseSnapshot.load(here.id, view: shown, context: context, in: $0) }
      #expect(mine == theirs)
    }
    let snapshot = try await here.desk.snapshot(here.id)
    let ids = Set(snapshot.rows.map(\.id))
    if snapshot.field(.property(parent)) != nil, snapshot.field(.property(children)) != nil {
      for row in snapshot.rows {
        guard case .pages(let pages) = row[.property(parent)] else { continue }
        #expect(ids.isSuperset(of: pages))
        for page in pages {
          guard case .pages(let back)? = snapshot.rows.first(where: { $0.id == page })?[.property(children)] else {
            Issue.record("a link is shown from one side only")
            continue
          }
          #expect(back.contains(row.id))
        }
      }
    }
  }

  private static func edit(
    _ tasks: TaskDatabase, _ parent: PropertyID, _ children: PropertyID, _ view: ViewID, _ random: inout DatabaseRandom
  ) async throws -> RowPatch? {
    let writes = tasks.desk.databases
    let rows = try await tasks.desk.snapshot(tasks.id).rows.map(\.id)
    let row = rows.randomElement(using: &random) ?? .new()
    let other = rows.randomElement(using: &random) ?? .new()
    let number = Int.random(in: 0..<100, using: &random)
    let label = try await tasks.desk.optionRecords(of: tasks.labels).randomElement(using: &random)?.id ?? .new()
    let property = [tasks.notes, tasks.points, tasks.priority, tasks.labels, tasks.due].randomElement(using: &random) ?? tasks.notes
    let texts = ["12", "2026-03-10", "Home, Work", "high", "", "yes"]
    switch Int.random(in: 0..<18, using: &random) {
    case 0: return try await writes.set(.words(texts[number % texts.count]), of: .property(tasks.notes), in: [row, other])
    case 1: return try await writes.setText(texts[number % texts.count], of: .property(property), in: [row], locale: Locale(identifier: "en_US"))
    case 2: return try await writes.toggleOption(label, of: tasks.labels, in: [row, other])
    case 3: return try await writes.toggleLink(to: other, of: number.isMultiple(of: 2) ? parent : children, in: row)
    case 4: return try await writes.set(.relation([row, other]), of: .property(children), in: [row])
    case 5: return try await writes.trashRows([row])
    case 6: return try await writes.moveRows([row], to: .before(other), in: tasks.id)
    case 7: return try await writes.moveRows([row], from: nil, to: .option(tasks.statuses[number % 3]), in: view, at: .after(other))
    case 8: try await writes.addRow(to: tasks.id, title: "New \(number)", in: view, group: .option(tasks.statuses[number % 3]))
    case 9: try await writes.addOption(OptionDraft("Option \(number % 4)"), to: tasks.labels)
    case 10: try await writes.renameOption(label, to: "Option \(number % 6)")
    case 11: try await writes.mergeOptions([label], into: tasks.labelOptions[0])
    case 12: try await writes.moveProperty(property, to: number.isMultiple(of: 2) ? .first : .after(tasks.status))
    case 13: try await writes.changeType(of: tasks.notes, to: [.text, .number, .multiSelect, .date][number % 4], makingOptions: number.isMultiple(of: 3))
    case 14: try await writes.moveColumn(.property(property), to: .first, in: view)
    case 15: try await writes.setGrouping(GroupingRule(.property(number.isMultiple(of: 2) ? tasks.status : tasks.labels)), of: view)
    case 16: try await writes.setSorts([SortRule(.property(property), ascending: number.isMultiple(of: 2))], of: view)
    default: return try await writes.setDays(DatabaseDay.today...DatabaseDay.today.adding(days: number), of: .property(tasks.due), in: row)
    }
    return nil
  }
}
