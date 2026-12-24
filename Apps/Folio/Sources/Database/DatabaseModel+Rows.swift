import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Where a new row goes and what it must hold there.
struct NewRowPlace {
  var group: RowGroup.Key?
  var spot = ListSpot<PageID>.last
  var cells: [PropertyID: CellValue] = [:]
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
    let view = view?.id
    let workspace = services.workspace
    let row: PageID
    if let template {
      let runner = TemplateRunner(workspace, language: Self.language)
      if template.hasForm {
        let form = try await workspace.read { try $0.template(template.id)?.form ?? [] }
        let context = try await runner.context(in: .database(database))
        let answers = TemplateForm.defaults(of: form, in: context)
        guard !asksFirst, TemplateForm.problems(with: answers, for: form, in: context).isEmpty else {
          window.navigator.sheet = .templatePicker(.newPage(.database(database)), chosen: template.id)
          return
        }
      }
      row = try await runner.create(template.id, in: .database(database), cells: place.cells)
      _ = try await changes.writes.fillRow(row, for: view, group: place.group)
      if place.spot != .last { _ = try await changes.writes.moveRows([row], to: place.spot, in: database) }
    } else {
      row = try await changes.writes.addRow(to: database, in: view, group: place.group, at: place.spot, cells: place.cells)
    }
    changes.register(RowPatch(added: [row], at: workspace.moment().millis), named: LocalizedStringResource("Add Row", table: "Database"))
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

  /// Everything on screen: not the rows under “Show More”, nor those in a hidden group.
  func selectAll() {
    guard let snapshot = snapshot.map(shown) else { return }
    selection = Set((snapshot.groups.isEmpty ? snapshot.rows : snapshot.groups.filter { !$0.isHidden }.flatMap(\.rows)).map(\.id))
  }

  /// Puts rows on the clipboard as a table, which a spreadsheet and this app both read.
  func copy(_ rows: [PageID]) {
    guard let snapshot else { return }
    DatabaseClipboard.set(ClipboardGrid.text(of: snapshot.grid(of: rows, as: ValueText(shown: snapshot.lookup))))
    window.say(LocalizedStringResource("\(rows.count) rows copied", table: "Database"), systemImage: "doc.on.doc")
  }

  /// Adds rows from a table on the clipboard, or changes the cells from a place on.
  func paste(from place: CellPlace? = nil) {
    guard let snapshot, let text = DatabaseClipboard.text, !text.isEmpty else { return }
    let grid = ClipboardGrid.rows(in: text)
    guard !grid.isEmpty, let target = GridTarget(snapshot, from: place?.row, place?.field ?? snapshot.columns.first?.key ?? .title, in: place?.group) else { return }
    window.perform(DatabaseErrors.headline) { [changes, window] in
      let pasted = try await changes.writes.paste(grid, into: target, locale: .autoupdatingCurrent)
      changes.register(pasted.patch, named: LocalizedStringResource("Paste", table: "Database"))
      if !pasted.skipped.isEmpty {
        window.say(
          LocalizedStringResource("\(pasted.skipped.count) values didn’t fit and were left out", table: "Database"), systemImage: "exclamationmark.triangle", intent: .warning)
      }
    }
  }
}

enum DatabaseClipboard {
  static var text: String? {
    #if os(macOS)
      NSPasteboard.general.string(forType: .string)
    #else
      UIPasteboard.general.string
    #endif
  }

  static func set(_ text: String) {
    #if os(macOS)
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #else
      UIPasteboard.general.string = text
    #endif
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
