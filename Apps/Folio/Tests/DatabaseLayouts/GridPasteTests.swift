import FolioCore
import Foundation
import ShadowDesignSystem
import Testing

@testable import Folio

@MainActor
@Suite("Pasting into a table", TestTimeLimit.standard)
struct GridPasteTests {
  /// A table with one row, whose choice of priority is selected.
  private static func selected() async throws -> (open: OpenDatabase, row: PageID, edits: GridEdits) {
    let open = try await OpenDatabase()
    let row = try await open.bench.add("Row", option: 0)
    let state = GridState()
    _ = state.map(try await open.load(), [])
    state.select(CellPlace(row: row, field: .property(open.bench.priority)))
    return (open, row, GridEdits(open.model, state))
  }

  @Test("should take text that the system kept back for a paste the owner refused")
  func shouldKnowARefusedPaste() {
    #expect(DatabaseClipboard.contents(of: nil, holdsText: true) == .refused)
  }

  @Test("should not take a clipboard without text for a paste the owner refused")
  func shouldKnowAClipboardWithoutText() {
    #expect(DatabaseClipboard.contents(of: nil, holdsText: false) == .nothing)
  }

  @Test("should read text that the system handed over as a table")
  func shouldReadATable() {
    #expect(DatabaseClipboard.contents(of: "A\tB", holdsText: true) == .table(cells: [[GridCell("A"), GridCell("B")]], locale: .autoupdatingCurrent))
  }

  @Test("should say that nothing was pasted when the owner refused")
  func shouldSayThatAPasteWasRefused() async throws {
    let (open, _, edits) = try await Self.selected()
    edits.paste(.refused)
    #expect(open.window.toasts.current != nil)
  }

  @Test("should say nothing about a clipboard that holds no text")
  func shouldSayNothingWithoutText() async throws {
    let (open, _, edits) = try await Self.selected()
    edits.paste(.nothing)
    #expect(open.window.toasts.current == nil)
  }

  @Test("should put what the clipboard holds into the selected cell")
  func shouldPasteATable() async throws {
    let (open, row, edits) = try await Self.selected()
    edits.paste(.table(cells: [[GridCell("High")]], locale: .autoupdatingCurrent))
    try await open.until(open.bench.priority, of: row, is: .option(open.bench.priorities[1]))
  }
}
