import FolioCore
import Foundation
import ShadowDesignSystem

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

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
    let selected = Set(rows(with: place, snapshot))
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

  /// The selected cells as a spreadsheet takes them.
  func text() -> String? {
    guard let snapshot = model.snapshot, let block = state.block else { return nil }
    let text = ValueText(snapshot.lookup, form: .data, locale: Self.posix)
    let fields = state.map.fields(in: block).compactMap(snapshot.field)
    let byID = Dictionary(snapshot.rows.map { ($0.id, $0) }) { first, _ in first }
    let grid = state.map.places[block.rows].compactMap { byID[$0.row] }.map { row in fields.map { $0.key == .title ? row.title : text.string(for: row[$0.key], in: $0) } }
    return ClipboardGrid.text(of: grid)
  }

  func copy() {
    guard let text = text() else { return }
    state.copied = text
    #if os(macOS)
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #else
      UIPasteboard.general.string = text
    #endif
  }

  func cut() {
    copy()
    clear()
  }

  func paste() {
    #if os(macOS)
      let text = NSPasteboard.general.string(forType: .string)
    #else
      let text = UIPasteboard.general.string
    #endif
    if let text { paste(text) }
  }

  func paste(_ text: String) {
    guard let snapshot = model.snapshot, let block = state.block, let corner = state.map.cell(row: block.rows.lowerBound, column: block.columns.lowerBound) else { return }
    let grid = ClipboardGrid.rows(in: text)
    guard let first = grid.first?.first else { return }
    // What was copied here reads the same everywhere; what comes from elsewhere is written the way the owner writes.
    let locale = text == state.copied ? Self.posix : .autoupdatingCurrent
    if grid.count == 1, grid[0].count == 1, !block.isSingle { return fill(block, with: first, locale) }
    guard let target = GridTarget(snapshot, from: corner.row, corner.field, in: corner.group) else { return }
    write(grid, into: target, locale) { paste in
      guard let end = state.map.position(of: corner), paste.added.isEmpty else { return }
      let columns = grid.map(\.count).max() ?? 1
      let last = state.map.cell(
        row: min(end.row + grid.count, state.map.places.count) - 1, column: min(end.column + columns, state.map.fields.count) - 1)
      if let last { state.select(from: corner, to: last) }
    }
  }

  /// Empties the selected cells. What is worked out stays.
  func clear() {
    guard let block = state.block else { return }
    fill(block, with: "", Self.posix)
  }

  private func fill(_ block: GridBlock, with text: String, _ locale: Locale) {
    let rows = state.map.rows(in: block)
    let fields = state.map.fields(in: block)
    let grid = Array(repeating: Array(repeating: text, count: fields.count), count: rows.count)
    write(grid, into: GridTarget(model.database, rows: rows, fields: fields, in: model.view?.id), locale)
  }

  private func write(_ grid: [[String]], into target: GridTarget, _ locale: Locale, done: @escaping @MainActor (GridPaste) -> Void = { _ in }) {
    let (changes, window) = (model.changes, model.window)
    let isLong = grid.count * (grid.first?.count ?? 0) > 400
    window.perform(DatabaseErrors.headline) {
      if isLong { state.isPasting = true }
      defer { state.isPasting = false }
      let paste = try await changes.writes.paste(grid, into: target, locale: locale)
      changes.register(paste.patch, named: LocalizedStringResource("Edit Cells", table: "DatabaseLayouts"))
      if !paste.skipped.isEmpty {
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

  private static let posix = Locale(identifier: "en_US_POSIX")
}
