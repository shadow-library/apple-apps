import FolioCore
import Testing

@testable import Folio

@MainActor
@Suite("Editing a formula", TestTimeLimit.standard)
struct FormulaEditingTests {
  @Test("should keep a formula with a mistake for whoever opens it next in the window")
  func shouldKeepUnfinishedFormulas() async throws {
    let open = try await OpenDatabase()
    let property = try await open.bench.writes.addProperty(PropertyDraft("Sum", .formula), to: open.bench.database)
    let database = open.bench.database
    let properties = try await open.bench.workspace.read { try $0.properties(of: database) }
    let editing = FormulaEditing(property, in: properties, model: open.model)
    editing.typed = "1 +"
    editing.finish()
    // The panel on a row's page loads the database anew each time.
    let other = DatabaseModel(database: database, style: .inline(nil), services: open.services, window: open.window)
    let again = FormulaEditing(property, in: properties, model: other)
    #expect(again.typed == "1 +")
    again.typed = "1 + 1"
    again.finish()
    #expect(FormulaEditing(property, in: properties, model: open.model).typed.isEmpty)
  }
}
