import FolioCore
import Foundation
import ShadowCore
import Testing

@testable import Folio

/// A view that a newer version set up, changed here with everything its options offer.
@MainActor
@Suite("A view of a newer version", TestTimeLimit.standard)
struct NewerViewTests {
  private static let options: JSONValue = [
    "icon": ["hologram": 1], "card_size": "giant", "preview": ["film": 1], "scale": "decade", "calculations": ["title": "guess"], "orbit": 7,
  ]
  private static let strangeCondition: JSONValue = ["field": "weather", "is": "sounds_like"]
  private static let strangeSort: JSONValue = ["field": "weather", "descending": true]
  private static let strangeGrouping: JSONValue = ["field": "weather", "by": "front"]

  private static func open(_ layout: ViewLayout, _ fields: [String: JSONValue]) async throws -> (OpenDatabase, Future) {
    let open = try await OpenDatabase(layout)
    let future = Future(open.bench.workspace)
    try await future.write(fields, to: open.bench.view.ref)
    return (open, future)
  }

  private static func until(_ isTrue: @MainActor () async throws -> Bool) async throws { try await LibraryBench.until(isTrue) }

  @Test func shouldSayWhichPartsItCannotRead() async throws {
    let known = FilterCondition(.title, .isNotEmpty).stored
    let fields: [String: JSONValue] = [
      "options": Self.options, "filter": ["all": [known, Self.strangeCondition]], "sorts": [Self.strangeSort], "grouping": Self.strangeGrouping,
      "columns": [["field": "weather"]],
    ]
    let (open, _) = try await Self.open(.table, fields)
    let view = try await open.load().view
    #expect(NewerParts(of: view).parts == [.icon, .properties, .filters, .sorts, .groups], "a table has no cards and no days")
    #expect(NewerParts(of: view).isShownNowhereElse)
    var shown = view
    shown.layout = .known(.board)
    #expect(NewerParts(of: shown).parts.contains(.layout), "a board has cards")
    #expect(NewerParts(of: try await OpenDatabase().load().view).parts.isEmpty)
  }

  @Test func shouldKeepALayoutItDoesNotHaveThroughEveryOtherSetting() async throws {
    let (open, future) = try await Self.open(.table, ["layout": "globe", "options": Self.options])
    let ref = open.bench.view.ref
    #expect(try await open.load().layout == .table)
    #expect(DatabaseWords.name(of: try #require(open.model.view).layout) == NewerVersion.name)
    open.model.editOptions { $0.wrapsCells = true }
    open.model.setCalculation(.countAll, of: .created)
    open.model.setSorts([SortRule(.title)])
    open.model.setFilter(.condition(FilterCondition(.title, .isNotEmpty)))
    open.model.setColumns([.property(open.bench.due)], visible: false)
    try await Self.until { try await future.field("columns", of: ref) != nil }
    try await Self.until { try await future.member("calculations", in: "options", of: ref) == ["title": "guess", "created": "count_all"] }
    #expect(try await future.field("layout", of: ref) == "globe")
    for name in ["icon", "card_size", "preview", "scale", "orbit"] {
      guard case .object(let stored) = Self.options else { return }
      #expect(try await future.member(name, in: "options", of: ref) == stored[name], "\(name)")
    }
    open.model.setLayout(.table)
    try await Self.until { try await future.field("layout", of: ref) == "table" }
    #expect(try await future.member("card_size", in: "options", of: ref) == "giant", "one part is replaced, not the others")
  }

  @Test func shouldChangeAFilterAroundWhatItCannotAsk() async throws {
    let known = FilterCondition(.title, .isNotEmpty).stored
    let (open, future) = try await Self.open(.table, ["filter": ["all": [known, Self.strangeCondition]]])
    let ref = open.bench.view.ref
    try await open.load()
    let editing = FilterEditing(open.model)
    let first = try #require(editing[.view].root.items.first?.id)
    #expect(editing[.view].node?.holdsUnknown == true && editing[.view].canClear)
    editing.edit(.view) { $0.update(first) { $0.comparison = .isEmpty } }
    editing.edit(.view) { $0.add(FilterCondition(.created, .isNotEmpty), to: nil) }
    editing.flush()
    let changed: JSONValue = ["all": [FilterCondition(.title, .isEmpty).stored, Self.strangeCondition, FilterCondition(.created, .isNotEmpty).stored]]
    try await Self.until { try await future.field("filter", of: ref) == changed }

    try await open.load { $0.view.filter?.conditions.count == 2 }
    editing.follow()
    editing.edit(.view) { $0.clear() }
    #expect(!editing[.view].isEmpty && !editing[.view].canClear, "there is nothing left to remove but what is not understood")
    editing.flush()
    try await Self.until { try await future.field("filter", of: ref) == ["all": [Self.strangeCondition]] }

    let left = try await open.load { $0.view.filter?.conditions.isEmpty == true }
    #expect(left.view.filter?.holdsUnknown == true)
    open.model.clearFilters()
    open.actions.clearFilters()
    editing.follow()
    let strange = try #require(editing[.view].root.items.first?.id)
    editing.edit(.view) { $0.remove(strange) }
    editing.flush()
    try await Self.until { try await future.field("filter", of: ref) == nil }
  }

  @Test func shouldSortBesideAnOrderItCannotFollow() async throws {
    let title: JSONValue = ["field": "title", "collation": "phonebook"]
    let (open, future) = try await Self.open(.table, ["sorts": [Self.strangeSort, title]])
    let ref = open.bench.view.ref
    try await open.load()
    open.actions.sort(by: .title, ascending: false)
    try await Self.until { try await future.field("sorts", of: ref) == [["field": "title", "descending": true, "collation": "phonebook"], Self.strangeSort] }
    try await open.load { $0.view.sorts.first?.field == .title }
    open.model.clearSorts()
    try await Self.until { try await future.field("sorts", of: ref) == [Self.strangeSort] }
    try await open.load { $0.view.sorts.count == 1 }
    open.model.clearSorts()
    #expect(try await future.field("sorts", of: ref) == [Self.strangeSort], "nothing is shown that could be taken away")
  }

  @Test func shouldNotEditTheGroupsItFallsBackToAsIfTheyWereTheOwners() async throws {
    let (open, future) = try await Self.open(.board, ["grouping": Self.strangeGrouping])
    let ref = open.bench.view.ref
    let shown = try await open.load()
    #expect(shown.grouping?.field == .property(open.bench.priority), "a board shows its columns by something")
    open.model.editGrouping { $0.hidesEmpty = true }
    open.model.editOptions { $0.wrapsCells = true }
    try await Self.until { try await future.field("options", of: ref) != nil }
    #expect(try await future.field("grouping", of: ref) == Self.strangeGrouping)
    // What the board shows already can be chosen, and is then the owner's.
    open.model.setGrouping(by: .property(open.bench.priority))
    try await Self.until { try await open.bench.workspace.read { try $0.view(open.bench.view) }?.grouping?.field == .property(open.bench.priority) }
  }

  @Test func shouldKeepASpanOfDaysItDoesNotKnowUntilOneIsChosen() async throws {
    let (open, future) = try await Self.open(.table, ["grouping": ["field": "created", "by": "season", "tint": 1]])
    let ref = open.bench.view.ref
    let rule = try #require(try await open.load().grouping)
    #expect(rule.granularity == .month && rule.hasUnknownGranularity)
    open.model.editGrouping { $0.hidesEmpty = true }
    try await Self.until { try await future.field("grouping", of: ref) == ["field": "created", "by": "season", "tint": 1, "hides_empty": true] }
    try await open.load { $0.grouping?.hidesEmpty == true }
    open.model.editGrouping { $0.setGranularity(.month) }
    try await Self.until { try await future.field("grouping", of: ref) == ["field": "created", "by": "month", "tint": 1, "hides_empty": true] }
  }

  @Test func shouldLookAtDaysWithoutKeepingAnotherStretchOfTime() async throws {
    let (open, future) = try await Self.open(.timeline, ["options": ["scale": "decade"]])
    let ref = open.bench.view.ref
    try await open.load()
    open.actions.keepScale(.week)
    open.model.editOptions { $0.wrapsCells = true }
    try await Self.until { try await future.field("options", of: ref) != ["scale": "decade"] }
    #expect(try await future.member("scale", in: "options", of: ref) == "decade")
    open.model.editOptions { $0.timelineScale = .month }
    try await open.load { !$0.view.options.hasUnknownTimelineScale }
    open.actions.keepScale(.week)
    try await Self.until { try await future.member("scale", in: "options", of: ref) == "week" }
  }
}
