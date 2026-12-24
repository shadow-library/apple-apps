import FolioCore
import Foundation
import ShadowCore
import ShadowDesignSystem
import ShadowStore
import Testing

@testable import Folio

/// Values, properties and options that a newer version wrote, beside the ways a value is changed here.
@MainActor
@Suite("Values of a newer version", TestTimeLimit.standard)
struct NewerValueTests {
  private static let orbit: JSONValue = ["orbit": 7]

  private static func hold(_ property: PropertyID, of row: PageID, in open: OpenDatabase) async throws -> EntityRef {
    let cell = FolioKey.cell(row: row, property)
    try await Future(open.bench.workspace).write([CommonField.naturalKey.rawValue: cell.stored, "value": orbit], to: cell.ref)
    return cell.ref
  }

  @Test func shouldNotWriteOverAValueWithAClickAKeyOrADrag() async throws {
    let open = try await OpenDatabase(.board)
    let (bench, future) = (open.bench, Future(open.bench.workspace))
    let (low, high) = (RowGroup.Key.option(bench.priorities[0]), RowGroup.Key.option(bench.priorities[1]))
    try await bench.writes.setGrouping(GroupingRule(.property(bench.priority)), of: bench.view)
    let rows = [try await bench.add("A", 0, option: 0), try await bench.add("B", 0, option: 0)]
    let (priority, due) = (try await Self.hold(bench.priority, of: rows[0], in: open), try await Self.hold(bench.due, of: rows[0], in: open))
    let snapshot = try await open.load()
    #expect(snapshot.rows.first { $0.id == rows[0] }?[.property(bench.priority)] == .unsupported)

    open.actions.drop(rows, from: low, to: high, at: nil)
    try await open.until(bench.priority, of: rows[1], is: .option(bench.priorities[1]))
    #expect(open.window.toasts.current != nil, "it says why a row stays")
    DateNudge.dayLater.apply(to: rows, open.model, snapshot)
    try await open.until(bench.due, of: rows[1], is: .date(DateValue(LayoutBench.today.adding(days: 1))))
    DateNudge.removeDate.apply(to: rows, open.model, snapshot)
    try await open.until(bench.due, of: rows[1], is: nil)
    open.model.move([rows[0]], from: nil, to: high)
    for cell in [priority, due] { #expect(try await future.field("value", of: cell) == Self.orbit) }

    // The editor writes once the owner has said so.
    open.model.set(.option(bench.priorities[0]), of: .property(bench.priority), in: [rows[0]])
    try await open.until(bench.priority, of: rows[0], is: .option(bench.priorities[0]))
  }

  @Test func shouldAskForAllRowsWhenOneHoldsSuchAValue() async throws {
    let open = try await OpenDatabase()
    let rows = [try await open.bench.add("A", option: 1), try await open.bench.add("B", option: 1)]
    let field = FieldKey.property(open.bench.priority)
    #expect(try await open.load().common(field, rows) == .options([open.bench.priorities[1]]))
    _ = try await Self.hold(open.bench.priority, of: rows[1], in: open)
    let snapshot = try await open.load { $0.rows.contains { $0[field] == .unsupported } }
    #expect(snapshot.common(field, rows) == .unsupported && snapshot.common(field, [rows[0]]) == .options([open.bench.priorities[1]]))
  }

  @Test func shouldLeaveACheckboxItCannotRead() async throws {
    let open = try await OpenDatabase()
    let done = try await open.bench.writes.addProperty(PropertyDraft("Done", .checkbox), to: open.bench.database)
    let rows = [try await open.bench.add("A"), try await open.bench.add("B")]
    let ref = try await Self.hold(done, of: rows[0], in: open)
    try await open.load { $0.rows.contains { $0[.property(done)] == .unsupported } }
    let edits = GridEdits(open.model, GridState())
    for row in rows { edits.toggle(CellPlace(row: row, field: .property(done))) }
    try await open.until(done, of: rows[1], is: .checkbox(true))
    #expect(try await Future(open.bench.workspace).field("value", of: ref) == Self.orbit)
  }

  @Test func shouldKeepWhatARollupAndANumberSayThroughOtherSettings() throws {
    var config = try #require(PropertyConfig(stored: ["rollup_function": "guess", "rollup_field": "weather", "number_style": "roman", "decimals": 2]))
    let relation = PropertyID.new()
    config.rollUp(through: relation)
    config.decimals = 3
    #expect(config.stored == ["rollup_function": "guess", "rollup_field": "weather", "rollup_relation": relation.stored, "number_style": "roman", "decimals": 3])
    config.rollUp(.title, offering: [.countAll])
    #expect(config.hasUnknownRollupFunction && config.rollupField == nil, "what it works out was not chosen yet")
    config.numberStyle = .plain
    #expect(!config.hasUnknownNumberStyle)
  }

  @Test func shouldKeepAPropertyOfAnUnknownTypeThroughARenameAndAMove() async throws {
    let open = try await OpenDatabase()
    let (future, due) = (Future(open.bench.workspace), open.bench.due)
    try await future.write(["type": "hologram", "config": ["depth": 3]], to: due.ref)
    let snapshot = try await open.load()
    let field = try #require(snapshot.field(.property(due)))
    #expect(DatabaseWords.symbol(of: field.form) == NewerVersion.symbol && !field.isEditable)
    try await open.bench.writes.renameProperty(due, to: "Depth")
    open.model.moveColumn(.property(due), to: .first)
    try await open.load { $0.fields.contains { $0.name == "Depth" } }
    #expect(try await future.fields(["type", "config"], of: due.ref) == ["type": "hologram", "config": ["depth": 3]])
  }
}
