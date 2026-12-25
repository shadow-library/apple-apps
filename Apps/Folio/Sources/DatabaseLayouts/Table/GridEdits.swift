import FolioCore
import Foundation
import ShadowDesignSystem

/// What the keyboard and the menus do to selected cells: copy, paste, clear, switch on and off.
struct GridEdits {
  let model: DatabaseModel
  let state: GridState

  init(_ model: DatabaseModel, _ state: GridState) {
    self.model = model
    self.state = state
  }

  /// On when every selected row is off, or some are, and off when all are on.
  func toggle(_ place: CellPlace) {
    guard let snapshot = model.snapshot, let field = snapshot.field(place.field), field.isEditable, field.shape == .flag else { return }
    let selected = Set(model.writable(rows(with: place, snapshot), [place.field]))
    guard !selected.isEmpty else { return }
    let isOn = snapshot.rows.lazy.filter { selected.contains($0.id) }.allSatisfy { $0[place.field] == .flag(true) }
    model.set(.checkbox(!isOn), of: place.field, in: Array(selected))
  }

  /// The rows an action on a cell is for: those selected in its column, or its own.
  private func rows(with place: CellPlace, _ snapshot: DatabaseSnapshot) -> [PageID] {
    guard let block = state.block, let position = state.map.position(of: place), block.rows.contains(position.row), block.columns.contains(position.column) else {
      return [place.row]
    }
    return state.map.rows(in: block)
  }

  /// The selected cells as they are copied.
  func cells() -> [[GridCell]]? {
    guard let snapshot = model.snapshot, let block = state.block else { return nil }
    let words = DatabaseClipboard.words(snapshot.lookup)
    let fields = state.map.fields(in: block).compactMap(snapshot.field)
    let byID = Dictionary(snapshot.rows.map { ($0.id, $0) }) { first, _ in first }
    return state.map.places[block.rows].compactMap { byID[$0.row] }.map { row in fields.map { GridCell($0, of: row, as: words) } }
  }

  func copy() { if let cells = cells() { DatabaseClipboard.copy(cells) } }

  func cut() {
    copy()
    clear()
  }

  func paste(_ contents: @autoclosure () -> DatabaseClipboard.Contents = DatabaseClipboard.contents) {
    guard let snapshot = model.snapshot, let block = state.block, let corner = state.map.cell(row: block.rows.lowerBound, column: block.columns.lowerBound) else { return }
    let contents = contents()
    if contents == .refused { return sayPasteWasRefused() }
    guard case .table(let cells, let locale) = contents, let first = cells.first?.first else { return }
    if cells.count == 1, cells[0].count == 1, !block.isSingle { return fill(block, with: first, locale) }
    guard let target = GridTarget(snapshot, from: corner.row, corner.field, in: corner.group) else { return }
    let columns = cells.map(\.count).max() ?? 1
    write(cells.count * columns) { writes in
      try await writes.paste(cells, into: target, locale: locale)
    } done: { paste in
      guard let end = state.map.position(of: corner), paste.added.isEmpty else { return }
      let last = state.map.cell(
        row: min(end.row + cells.count, state.map.places.count) - 1, column: min(end.column + columns, state.map.fields.count) - 1)
      if let last { state.select(from: corner, to: last) }
    }
  }

  private func sayPasteWasRefused() {
    let message = LocalizedStringResource(
      "Nothing was pasted, because Shadow Folio was not allowed to read the clipboard. Paste again and choose Allow Paste, or allow it in the Settings app.",
      table: "DatabaseLayouts")
    model.window.say(message, systemImage: "exclamationmark.triangle", intent: .warning)
  }

  /// Empties the selected cells. What is worked out stays.
  func clear() {
    guard let block = state.block else { return }
    fill(block, with: GridCell(), .autoupdatingCurrent)
  }

  private func fill(_ block: GridBlock, with cell: GridCell, _ locale: Locale) {
    let target = GridTarget(model.database, rows: state.map.rows(in: block), fields: state.map.fields(in: block), in: model.view?.id)
    write(target.rows.count * target.fields.count) { writes in try await writes.fill(target, with: cell, locale: locale) }
  }

  private func write(
    _ count: Int, _ work: @escaping @MainActor (DatabaseWrites) async throws -> GridPaste, done: @escaping @MainActor (GridPaste) -> Void = { _ in }
  ) {
    let (changes, window) = (model.changes, model.window)
    let turn = window.steps.turn
    window.perform(DatabaseErrors.headline) {
      if count > 400 { state.isPasting = true }
      defer { state.isPasting = false }
      let paste = try await work(changes.writes)
      changes.register(paste.patch, named: LocalizedStringResource("Edit Cells", table: "DatabaseLayouts"), since: turn)
      if !paste.kept.isEmpty {
        window.say(NewerVersion.note, systemImage: NewerVersion.symbol)
      } else if !paste.skipped.isEmpty {
        window.say(LocalizedStringResource("\(paste.skipped.count) values didn’t fit their column and were left out.", table: "DatabaseLayouts"), intent: .warning)
      }
      done(paste)
    }
  }

  /// Adds a condition that keeps the rows with the value of a cell; nil where a value is no single thing to look for.
  func condition(_ place: CellPlace) -> FilterCondition? {
    guard let row = model.snapshot?.rows.first(where: { $0.id == place.row }) else { return nil }
    guard let field = model.snapshot?.field(place.field) else { return nil }
    let offered = FilterOperator.offered(for: field)
    func condition(_ comparison: FilterOperator, _ operand: FilterOperand) -> FilterCondition? {
      offered.contains(comparison) ? FilterCondition(place.field, comparison, operand) : nil
    }
    if place.field == .title { return condition(.equals, .text(row.title)) }
    switch row[place.field] {
    case .empty: return condition(.isEmpty, .none)
    case .text(let text): return condition(.equals, .text(text))
    case .number(let number): return condition(.equals, .number(number))
    case .flag(let flag): return condition(.equals, .flag(flag))
    case .date(let date): return condition(.equals, .day(date.start))
    case .options(let ids): return condition(.equals, .options(ids)) ?? condition(.contains, .options(ids))
    case .pages(let ids): return condition(.contains, .pages(ids))
    case .tags(let ids): return condition(.contains, .tags(ids))
    case .files, .list, .error: return nil
    }
  }
}
