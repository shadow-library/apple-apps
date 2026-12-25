import FolioCore
import Foundation
import Testing

@testable import Folio

/// A database that is open in a window, without its views.
@MainActor
struct OpenDatabase {
  let bench: LayoutBench
  let services: FolioServices
  let window = FolioWindowModel()
  let model: DatabaseModel

  init(_ layout: ViewLayout = .table) async throws {
    let bench = try await LayoutBench(layout)
    self.bench = bench
    services = LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults())
    model = DatabaseModel(database: bench.database, style: .inline(bench.view), services: services, window: window)
  }

  var actions: LayoutActions { LayoutActions(model) }

  /// Loads the view once, as it is now.
  @discardableResult
  func load(until isTrue: @escaping @MainActor (DatabaseSnapshot) -> Bool = { _ in true }) async throws -> DatabaseSnapshot {
    let model = model
    let loading = Task { await model.observe() }
    defer { loading.cancel() }
    try await LibraryBench.until { !model.isLoading && model.snapshot.map(isTrue) == true }
    return try #require(model.snapshot)
  }

  func cell(_ property: PropertyID, of row: PageID) async throws -> CellValue? { try await bench.workspace.read { try $0.cells(of: row)[property] } }

  /// Waits for a write that a button asked for.
  func until(_ property: PropertyID, of row: PageID, is value: CellValue?, at location: SourceLocation = #_sourceLocation) async throws {
    let deadline = ContinuousClock.now + .seconds(20)
    while try await cell(property, of: row) != value {
      try #require(ContinuousClock.now < deadline && window.failure == nil, sourceLocation: location)
      try await Task.sleep(for: .milliseconds(5))
    }
  }
}

@MainActor
@Suite("Working on a database", TestTimeLimit.standard)
struct DatabaseModelTests {
  private static let today = LayoutBench.today

  @Test("should not type what an edit began with over the value again when its cell comes back into sight")
  func shouldBeginAnEditOnce() async throws {
    let open = try await OpenDatabase()
    let rows = [try await open.bench.add("A"), try await open.bench.add("B")]
    let snapshot = try await open.load()
    let state = GridState()
    _ = state.map(snapshot, [])
    let places = rows.map { CellPlace(row: $0, field: .title) }
    state.edit(places[0], open.model, typed: "W")
    #expect(open.model.editing == places[0] && state.typed == "W")
    state.editorHasGone(from: places[0], open.model)
    #expect(open.model.editing == places[0] && state.typed == nil, "what was typed is stored by now")
    state.edit(places[1], open.model, typed: "X")
    state.editorHasGone(from: places[0], open.model)
    #expect(state.typed == "X", "the editor that opened meanwhile begins with its own")
  }

  @Test("should paste what was copied here as it was, and other tables as the owner writes")
  func shouldKnowItsOwnCopies() async throws {
    let open = try await OpenDatabase()
    _ = try await open.bench.add("", 0, option: 1)
    let snapshot = try await open.load()
    let cells = snapshot.cells(as: DatabaseClipboard.words(snapshot.lookup))
    let text = DatabaseClipboard.text(for: cells)
    #expect(text.hasPrefix("\tHigh\t\(Self.today.description)"), "values, not the words of the screen")
    let own = try #require(DatabaseClipboard.table(in: text))
    #expect(own.cells == cells && own.cells[0][1].value == .options([open.bench.priorities[1]]) && own.locale.identifier == "en_US_POSIX")
    let other = try #require(DatabaseClipboard.table(in: "High\n\n"))
    #expect(other.cells == [[GridCell("High")], [GridCell("")]] && other.locale == .autoupdatingCurrent)
    #expect(DatabaseClipboard.table(in: "") == nil)
    _ = DatabaseClipboard.text(for: [[GridCell()]])
    #expect(DatabaseClipboard.table(in: "")?.cells == [[GridCell()]], "one empty cell empties what it is pasted over")
  }

  @Test("should load the values of a hidden property when an editor asks for them")
  func shouldLoadHiddenValues() async throws {
    let open = try await OpenDatabase()
    let row = try await open.bench.add("Row", option: 0)
    let field = FieldKey.property(open.bench.priority)
    try await open.bench.writes.setColumns([field], visible: false, of: open.bench.view)
    #expect(try await open.load().rows[0].holds(field) == false)
    open.model.query.hidden = field
    let loaded = try await open.load { $0.rows.first?.holds(field) == true }
    #expect(loaded.rows.map(\.id) == [row] && loaded.rows[0][field] == .options([open.bench.priorities[0]]))
  }

  @Test("should move a row on with every press of a key that is held")
  func shouldAddUpSteps() async throws {
    let open = try await OpenDatabase(.timeline)
    let rows = [try await open.bench.add("A", 0, to: 1), try await open.bench.add("B"), try await open.bench.add("C")]
    let snapshot = try await open.load()
    // Nothing is loaded again between the presses.
    for _ in 0..<3 { DateNudge.dayLater.apply(to: [rows[0]], open.model, snapshot) }
    DateNudge.endLater.apply(to: [rows[0]], open.model, snapshot)
    try await open.until(open.bench.due, of: rows[0], is: .date(DateValue(Self.today.adding(days: 3), end: Self.today.adding(days: 5))))
    for _ in 0..<2 { open.model.move(rows[0], by: 1, among: rows) }
    let moved = try await open.load { $0.rows.last?.id == rows[0] }
    #expect(moved.rows.map(\.id) == [rows[1], rows[2], rows[0]])
  }

  @Test("should take the separate end away with the date")
  func shouldRemoveBothDates() async throws {
    let open = try await OpenDatabase(.timeline)
    let end = try await open.bench.writes.addProperty(PropertyDraft("End", .date), to: open.bench.database)
    try await open.bench.writes.editOptions(of: open.bench.view) { $0.endField = .property(end) }
    let row = try await open.bench.add("A", 0)
    try await open.bench.writes.set(.date(DateValue(Self.today.adding(days: 9))), of: .property(end), in: [row])
    let snapshot = try await open.load()
    #expect(snapshot.datedRows().dated.first?.dayCount == 10)
    DateNudge.removeDate.apply(to: [row], open.model, snapshot)
    try await open.until(end, of: row, is: nil)
    #expect(try await open.cell(open.bench.due, of: row) == nil, "both in one write")
  }

  @Test("should drop a selection into a group from wherever its rows are")
  func shouldDropRowsOfSeveralGroups() async throws {
    let open = try await OpenDatabase(.board)
    let (low, high) = (RowGroup.Key.option(open.bench.priorities[0]), RowGroup.Key.option(open.bench.priorities[1]))
    let rows = [try await open.bench.add("A", option: 0), try await open.bench.add("B", option: 1), try await open.bench.add("C")]
    try await open.bench.writes.setGrouping(GroupingRule(.property(open.bench.priority)), of: open.bench.view)
    try await open.bench.writes.setSorts([SortRule(.title, ascending: true)], of: open.bench.view)
    let snapshot = try await open.load()
    #expect(!open.actions.canArrange)
    #expect(open.actions.canDrop(rows, from: high, to: high, snapshot), "two of them are elsewhere")
    #expect(!open.actions.canDrop([rows[1]], from: high, to: high, snapshot) && open.actions.canDrop([rows[1]], from: high, to: low, snapshot))
    open.actions.drop(rows, from: high, to: high, at: nil)
    for row in rows { try await open.until(open.bench.priority, of: row, is: .option(open.bench.priorities[1])) }
    let grouped = try await open.load { $0.groups.first { $0.key == high }?.rows.count == 3 }
    open.actions.drop(rows, from: high, to: RowGroup.Key.none, at: nil)
    for row in rows { try await open.until(open.bench.priority, of: row, is: nil) }
    #expect(grouped.groups.count >= 2)
  }

  @Test("should put a row that a template asks questions for where it was asked for")
  func shouldKeepThePlaceOfARowWithQuestions() async throws {
    let open = try await OpenDatabase(.board)
    let bench = open.bench
    let templates = TemplateWrites(bench.workspace)
    let template = try await templates.create(.page, named: "Task", for: bench.database)
    try await templates.setForm([FormField(key: "who", label: "Who?", required: true)], of: template.id)
    try await templates.setDefault(template.id, forRowsOf: bench.database)
    try await bench.writes.setGrouping(GroupingRule(.property(bench.priority)), of: bench.view)
    let first = try await bench.add("First")
    let last = try await bench.add("Last")
    try await open.load()
    let group = RowGroup.Key.option(bench.priorities[1])
    open.model.addRow(in: group, at: .after(first), cells: [bench.due: .date(DateValue(Self.today))])
    try await LibraryBench.until { open.window.navigator.sheet != nil }
    guard case .templatePicker(let target, let chosen) = open.window.navigator.sheet else {
      Issue.record("The form should be open.")
      return
    }
    #expect(chosen == template.id)
    let picker = TemplatePickerModel(target: target, chosen: chosen.map { .own($0) }, services: open.services, window: open.window)
    #expect(picker.makesPage && !picker.canChoosePlace)
    await picker.load()
    #expect(await picker.create() == false, "the answer is missing")
    picker.draft.given["who"] = .text("Ann")
    #expect(await picker.create())
    let rows = try await open.load { $0.rows.count == 3 }.rows.map(\.id)
    #expect(rows.first == first && rows.last == last)
    #expect(try await open.cell(bench.priority, of: rows[1]) == .option(bench.priorities[1]))
    #expect(try await open.cell(bench.due, of: rows[1]) == .date(DateValue(Self.today)))
  }

  @Test("should duplicate rows together, each beside its own")
  func shouldDuplicateRows() async throws {
    let open = try await OpenDatabase()
    let rows = [try await open.bench.add("A"), try await open.bench.add("B")]
    try await open.load()
    open.model.duplicate(rows)
    let loaded = try await open.load { $0.rows.count == 4 }
    #expect(loaded.rows.map { $0.title.first } == ["A", "A", "B", "B"] && loaded.rows[0].id == rows[0] && loaded.rows[2].id == rows[1])
  }

  @Test("should end an edit whose group is folded away")
  func shouldEndAnEditInAFoldedGroup() async throws {
    let open = try await OpenDatabase()
    let row = try await open.bench.add("A", option: 0)
    try await open.bench.writes.setGrouping(GroupingRule(.property(open.bench.priority)), of: open.bench.view)
    let snapshot = try await open.load()
    let groups = snapshot.groups
    let low = try #require(groups.first { $0.key == .option(open.bench.priorities[0]) })
    let place = CellPlace(row: row, field: .title, group: low.key)
    let folds = GroupFolds()
    open.model.editing = place
    folds.set(groups.filter { $0.key != low.key }, folded: true, open.model)
    #expect(open.model.editing == place)
    folds.toggle(low, open.model)
    #expect(open.model.editing == nil && folds.isFolded(low))
  }
}
