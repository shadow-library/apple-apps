import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowDesignSystem
import Testing

@testable import Folio

@MainActor
@Suite("Bringing back deleted parts of a database", TestTimeLimit.standard)
struct DeletedPartsTests {
  private static func deleted(_ open: OpenDatabase) async throws -> [DeletedDatabaseParts.Item] {
    try await open.bench.workspace.read { [database = open.bench.database] in try DeletedDatabaseParts.load(of: database, in: $0)?.items ?? [] }
  }

  private static func names(_ open: OpenDatabase) async throws -> [String] { try await deleted(open).map(\.part.name) }

  private static func restore(_ name: String, _ open: OpenDatabase) async throws {
    open.window.toasts.dismissAll()
    open.model.restore(try #require(try await deleted(open).first { DeletedPartWords.name(of: $0.part) == name }))
    try await LibraryBench.until { open.window.toasts.current != nil || open.window.failure != nil }
  }

  private static func message(_ open: OpenDatabase) -> String? { open.window.toasts.current.map { String(localized: $0.message) } }

  @Test("should bring a property back with its values and take that back from the message")
  func shouldRestoreAProperty() async throws {
    let open = try await OpenDatabase()
    let (bench, field) = (open.bench, FieldKey.property(open.bench.priority))
    let row = try await bench.add("Row", option: 1)
    try await open.load()
    open.model.deleteProperty(bench.priority, named: "Priority")
    try await LibraryBench.until { open.window.toasts.current != nil }
    #expect(try await Self.names(open) == ["Priority"])
    try await Self.restore("Priority", open)
    #expect(Self.message(open) == "“Priority” restored")
    let loaded = try await open.load { $0.field(field) != nil }
    #expect(loaded.rows.map(\.id) == [row] && loaded.rows[0][field] == .options([bench.priorities[1]]))
    let undo = try #require(open.window.toasts.current?.action)
    #expect(undo.identifier == DatabaseAccessibilityID.undo)
    undo.perform()
    try await LibraryBench.until { try await Self.names(open) == ["Priority"] }
    undo.perform()
    try await open.load { $0.field(field) == nil }
    #expect(open.window.failure == nil, "what is deleted already needs no undoing")
  }

  @Test("should say the name a property or an option comes back under")
  func shouldSayTheNewName() async throws {
    let open = try await OpenDatabase()
    let bench = open.bench
    try await bench.writes.deleteProperty(bench.due)
    try await bench.writes.addProperty(PropertyDraft("Due", .text), to: bench.database)
    try await Self.restore("Due", open)
    #expect(Self.message(open) == "“Due” restored as “Due 2”")
    try await bench.writes.deleteOption(bench.priorities[0])
    try await bench.writes.addOption(OptionDraft("low"), to: bench.priority)
    try await Self.restore("Low", open)
    #expect(Self.message(open) == "“Low” restored as “Low 2”")
    try #require(open.window.toasts.current?.action).perform()
    try await LibraryBench.until { try await Self.names(open) == ["Low 2"] }
  }

  @Test("should bring both sides of a relation back and take both away again")
  func shouldRestoreBothSides() async throws {
    let open = try await OpenDatabase()
    let bench = open.bench
    let other = try await PageWrites(bench.workspace).createDatabase(DatabaseDraft(title: "People")).page
    let (near, far) = try await bench.writes.addTwoWayRelation("Owner", in: bench.database, to: other, otherName: "Tasks")
    try await bench.writes.deleteProperty(near, withOtherSide: true)
    let item = try #require(try await Self.deleted(open).first)
    #expect(DeletedPartWords(item).lines.last == "Its other side “Tasks” in “People” comes back too.")
    func live() async throws -> [Bool] { try await bench.workspace.read { reads in try [near, far].map { try reads.property($0) != nil } } }
    try await Self.restore("Owner", open)
    #expect(try await live() == [true, true])
    try #require(open.window.toasts.current?.action).perform()
    try await LibraryBench.until { try await live() == [false, false] }
    try await PageWrites(bench.workspace).setLocked(true, other)
    let locked = try #require(try await Self.deleted(open).first)
    #expect(DeletedPartWords(locked).lines.last == "Its other side “Tasks” in “People” comes back too. Unlock “People” first.")
    try await Self.restore("Owner", open)
    #expect(open.window.failure?.headline == "This is locked. Unlock it to change it.")
    #expect(try await live() == [false, false])
  }

  @Test("should show a view that comes back, and the one before once that is undone")
  func shouldRestoreAView() async throws {
    let open = try await OpenDatabase()
    let bench = open.bench
    let board = try await bench.writes.addView("Mine", .board, to: bench.database)
    try await open.load { $0.views.contains { $0.id == board } }
    try await bench.writes.deleteView(board)
    try await open.load { !$0.views.contains { $0.id == board } }
    try await Self.restore("Mine", open)
    #expect(open.model.query.view == board)
    try await open.load { $0.view.id == board }
    try #require(open.window.toasts.current?.action).perform()
    try await LibraryBench.until { open.model.query.view == bench.view }
    #expect(try await Self.names(open) == ["Mine"])
  }

  @Test("should leave the view on screen that was opened since when a restored one is taken back")
  func shouldStayOnTheViewOpenedSince() async throws {
    let open = try await OpenDatabase()
    let bench = open.bench
    let (board, list) = (try await bench.writes.addView("Mine", .board, to: bench.database), try await bench.writes.addView("Other", .list, to: bench.database))
    try await bench.writes.deleteView(board)
    try await open.load()
    try await Self.restore("Mine", open)
    try await open.load { $0.view.id == board }
    open.model.show(list)
    try await open.load { $0.view.id == list }
    try #require(open.window.toasts.current?.action).perform()
    try await LibraryBench.until { try await Self.names(open) == ["Mine"] }
    let loaded = try await open.load { !$0.views.contains { $0.id == board } }
    #expect(loaded.view.id == list && open.model.query.view == list)
  }

  @Test("should say so when what the message would bring back is gone")
  func shouldSayWhenNothingComesBack() async throws {
    let open = try await OpenDatabase()
    let bench = open.bench
    let options = try await bench.workspace.read { [priority = bench.priority] in try $0.options(of: priority) }
    open.model.deleteOption(options[0])
    try await LibraryBench.until { open.window.toasts.current != nil }
    // As when another device deletes the whole property meanwhile.
    try await bench.writes.deleteProperty(bench.priority)
    try #require(open.window.toasts.current?.action).perform()
    try await LibraryBench.until { open.window.failure != nil }
    #expect(open.window.failure?.headline == "This isn’t in your workspace anymore.")
  }

  @Test("should not offer to delete the only view again")
  func shouldKeepTheOnlyView() async throws {
    let open = try await OpenDatabase()
    let views = try await open.load().views.map(\.id)
    // As when two devices each delete the view that the other keeps.
    try await open.bench.workspace.write { _, transaction in for view in views { try ViewRecord.remove(view, in: &transaction) } }
    try await open.load { $0.views.isEmpty }
    try await Self.restore("Table", open)
    #expect(Self.message(open) == "“Table” restored" && open.window.toasts.current?.action == nil)
    let loaded = try await open.load { !$0.views.isEmpty }
    #expect(loaded.views.map(\.id) == [open.model.query.view] && views.contains(loaded.view.id))
  }

  @Test("should restore nothing while the database is locked")
  func shouldKeepALockedDatabase() async throws {
    let open = try await OpenDatabase()
    try await open.bench.writes.deleteProperty(open.bench.due)
    try await PageWrites(open.bench.workspace).setLocked(true, open.bench.database)
    #expect(PanelPage.deleted.changesSetup, "the page says that it is locked")
    try await Self.restore("Due", open)
    #expect(open.window.failure?.headline == "This is locked. Unlock it to change it.")
    #expect(try await Self.names(open) == ["Due"])
  }

  @Test("should say what each part was, when it went and how much it holds")
  func shouldDescribeParts() async throws {
    let open = try await OpenDatabase()
    let bench = open.bench
    for title in ["One", "Two"] { _ = try await bench.add(title, 0, option: 0) }
    let formula = try await bench.writes.addProperty(PropertyDraft("Sum", .formula), to: bench.database)
    let (parent, _) = try await bench.writes.addTwoWayRelation("Parent", in: bench.database, to: bench.database, otherName: "Children")
    let view = try await bench.writes.addView("", .timeline, to: bench.database)
    for option in bench.priorities { try await bench.writes.deleteOption(option) }
    try await bench.writes.deleteProperty(bench.due)
    try await bench.writes.deleteProperty(formula)
    try await bench.writes.deleteProperty(parent, withOtherSide: true)
    try await bench.writes.deleteView(view)
    let items = try await Self.deleted(open)
    let today = "Deleted " + Date().formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "en_US")))
    let words = items.map { DeletedPartWords($0, locale: Locale(identifier: "en_US")) }
    #expect(words.map(\.name) == ["Timeline", "Parent", "Sum", "Due", "High", "Low"])
    #expect(
      words.map { $0.lines.filter { $0 != today } } == [
        ["View · Timeline"], ["Property · Relation", "Not used in any row", "Its other side “Children” comes back too."], ["Property · Formula"],
        ["Property · Date", "Used in 2 rows"], ["Option of “Priority”", "Not used in any row"], ["Option of “Priority”", "Used in 2 rows"],
      ])
    #expect(words.allSatisfy { $0.lines.contains(today) } && Set(words.map(\.key)).count == 6)
  }
}
