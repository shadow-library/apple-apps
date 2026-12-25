import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// Where a new row goes and what it must hold there.
nonisolated struct NewRowPlace: Hashable {
  /// The view it is added in, whose filter it should pass.
  var view: ViewID?
  var group: RowGroup.Key?
  var spot = ListSpot<PageID>.last
  var cells: [PropertyID: CellValue] = [:]

  /// Makes the row from a template and puts it where it was asked for.
  func make(
    _ template: TemplateID, answers: FormAnswers = FormAnswers(), in database: PageID, _ runner: TemplateRunner, _ writes: DatabaseWrites
  ) async throws -> PageID {
    let row = try await runner.create(template, answers: answers, in: .database(database), cells: cells)
    _ = try await writes.fillRow(row, for: view, group: group)
    if spot != .last { _ = try await writes.moveRows([row], to: spot, in: database) }
    return row
  }
}

extension DatabaseModel {
  /// For the dates and words a template fills in.
  private static var language: TemplateLanguage {
    TemplateLanguage(.autoupdatingCurrent, yes: String(localized: "Yes", table: "Database"), no: String(localized: "No", table: "Database"))
  }

  /// Adds a row from a template the owner chose.
  func addRow(from template: TemplateSummary) {
    window.perform(DatabaseErrors.headline) { [self] in try await makeRow(from: template, asksFirst: true, NewRowPlace()) }
  }

  func addEmptyRow() {
    window.perform(DatabaseErrors.headline) { [self] in try await makeRow(from: nil, asksFirst: false, NewRowPlace()) }
  }

  /// A template that asks questions opens its form. A default one asks only when it could not do without the answers, so that adding a row stays one click.
  func makeRow(from template: TemplateSummary?, asksFirst: Bool, _ place: NewRowPlace) async throws {
    var place = place
    place.view = view?.id
    let (workspace, turn) = (services.workspace, window.steps.turn)
    let row: PageID
    if let template {
      let runner = TemplateRunner(workspace, language: Self.language)
      if template.hasForm {
        let form = try await workspace.read { try $0.template(template.id)?.form ?? [] }
        let context = try await runner.context(in: .database(database))
        let answers = TemplateForm.defaults(of: form, in: context)
        guard !asksFirst, TemplateForm.problems(with: answers, for: form, in: context).isEmpty else {
          window.navigator.sheet = .templatePicker(.newRow(database, place), chosen: template.id)
          return
        }
      }
      row = try await place.make(template.id, in: database, runner, changes.writes)
    } else {
      row = try await changes.writes.addRow(to: database, in: place.view, group: place.group, at: place.spot, cells: place.cells)
    }
    changes.register(RowPatch(added: [row], at: workspace.moment().millis), named: LocalizedStringResource("Add Row", table: "Database"), since: turn)
    startEditing(added: row, in: place.group)
    try? await Task.sleep(for: .seconds(2))
    guard !stopAwaiting(row), isObserving else { return }
    let open = ShadowToastButton(LocalizedStringResource("Open", table: "Database"), identifier: DatabaseAccessibilityID.openHidden) { [window] in
      window.navigator.push(.page(row))
    }
    window.say(LocalizedStringResource("The new row is hidden by the search or a filter", table: "Database"), systemImage: "line.3.horizontal.decrease", action: open)
  }

  /// Rows in the order of the view, whichever way they were selected.
  func ordered(_ rows: Set<PageID>) -> [PageID] {
    guard let snapshot else { return Array(rows) }
    return snapshot.rows.map(\.id).filter(rows.contains)
  }

  /// Those of the rows whose values a click, a key or a drag may write. One that only a newer version can read is replaced in its editor alone, which asks first, so its
  /// row is left out and the window says why.
  func writable(_ rows: [PageID], _ fields: [FieldKey?]) -> [PageID] {
    let (asked, fields) = (Set(rows), fields.compactMap(\.self))
    let held = snapshot?.rows.filter { row in asked.contains(row.id) && fields.contains { row[$0] == .unsupported } } ?? []
    guard !held.isEmpty else { return rows }
    window.say(NewerVersion.note, systemImage: NewerVersion.symbol)
    let left = asked.subtracting(held.map(\.id))
    return rows.filter(left.contains)
  }

  /// Everything on screen: not the rows under “Show More”, nor those in a hidden group.
  func selectAll() {
    guard let snapshot = snapshot.map(shown) else { return }
    selection = Set((snapshot.groups.isEmpty ? snapshot.rows : snapshot.groups.filter { !$0.isHidden }.flatMap(\.rows)).map(\.id))
  }

  /// Puts rows on the clipboard as a table, which a spreadsheet and this app both read.
  func copy(_ rows: [PageID]) {
    guard let snapshot else { return }
    DatabaseClipboard.copy(snapshot.cells(of: rows, as: DatabaseClipboard.words(snapshot.lookup)))
    window.say(LocalizedStringResource("\(rows.count) rows copied", table: "Database"), systemImage: "doc.on.doc")
  }

  /// Adds rows from a table on the clipboard, or changes the cells from a place on.
  func paste(from place: CellPlace? = nil) {
    guard let snapshot, let (cells, locale) = DatabaseClipboard.table,
      let target = GridTarget(snapshot, from: place?.row, place?.field ?? snapshot.columns.first?.key ?? .title, in: place?.group)
    else { return }
    let turn = window.steps.turn
    window.perform(DatabaseErrors.headline) { [changes, window] in
      let pasted = try await changes.writes.paste(cells, into: target, locale: locale)
      changes.register(pasted.patch, named: LocalizedStringResource("Paste", table: "Database"), since: turn)
      if !pasted.kept.isEmpty {
        window.say(NewerVersion.note, systemImage: NewerVersion.symbol)
      } else if !pasted.skipped.isEmpty {
        window.say(
          LocalizedStringResource("\(pasted.skipped.count) values didn’t fit and were left out", table: "Database"), systemImage: "exclamationmark.triangle", intent: .warning)
      }
    }
  }
}

extension DatabaseModel {
  /// What there is room for: all rows on the database's own page, the first ones in the text of another. Months, bars and columns take no more room for more rows.
  func shown(_ snapshot: DatabaseSnapshot) -> DatabaseSnapshot {
    guard let rowLimit, [.table, .list, .gallery].contains(snapshot.layout) else { return snapshot }
    return snapshot.showing(first: rowLimit)
  }

  func showMore() { rowLimit = (rowLimit ?? 0) + Self.moreRows }

  private static var moreRows: Int { 25 }
}

nonisolated extension DatabaseSnapshot {
  /// What rows share, for an editor of all of them to start from; rows that differ start from nothing. One value of a newer version speaks for all, since the editor
  /// would write over it too.
  func common(_ field: FieldKey, _ rows: [PageID]) -> ComputedValue {
    let chosen = Set(rows)
    let values = self.rows.lazy.filter { chosen.contains($0.id) }.map { $0[field] }
    if values.contains(.unsupported) { return .unsupported }
    guard let first = values.first, values.allSatisfy({ $0 == first }) else { return .empty }
    return first
  }
}
