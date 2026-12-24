import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The menu of a row in any layout: what this layout can do with it, then what can be done with rows everywhere. Everything a drag does is here too.
struct LayoutRowMenu: View {
  let row: PageID
  let group: RowGroup.Key?
  let model: DatabaseModel
  var insertsBeside = false

  private var actions: LayoutActions { LayoutActions(model) }

  var body: some View { if let snapshot = model.snapshot { items(snapshot) } }

  @ViewBuilder
  private func items(_ snapshot: DatabaseSnapshot) -> some View {
    let rows = actions.affected(by: row, snapshot)
    if rows.count == 1 {
      Button {
        model.editing = CellPlace(row: row, field: .title, group: group)
      } label: {
        Label(title: { Text("Rename", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "pencil") })
      }
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuRename)
    }
    Button {
      actions.toggle(row)
    } label: {
      if model.selection.contains(row) {
        Label(title: { Text("Deselect", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "circle") })
      } else {
        Label(title: { Text("Select", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "checkmark.circle") })
      }
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuSelect)
    Divider()
    if insertsBeside, rows.count == 1 { inserting }
    if actions.canArrange { arranging(rows, snapshot) }
    if actions.canChangeGroup(snapshot), !snapshot.groups.isEmpty { moving(rows, snapshot) }
    if LayoutActions.canChangeDates(snapshot), snapshot.layout == .calendar || snapshot.layout == .timeline { LayoutDateMenu(rows: rows, model: model, snapshot: snapshot) }
    Divider()
    RowActionsMenu(rows: rows, model: model)
  }

  @ViewBuilder
  private var inserting: some View {
    Button {
      model.addRow(in: group, at: .before(row))
    } label: {
      Label(title: { Text("Insert Row Above", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "arrow.up.to.line") })
    }
    .disabled(!actions.canArrange)
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuInsertAbove)
    Button {
      model.addRow(in: group, at: .after(row))
    } label: {
      Label(title: { Text("Insert Row Below", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "arrow.down.to.line") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuInsertBelow)
  }

  @ViewBuilder
  private func arranging(_ rows: [PageID], _ snapshot: DatabaseSnapshot) -> some View {
    let siblings = RowSiblings(snapshot, group: group)
    Button {
      if let spot = siblings.up(rows) { model.move(rows, to: spot) }
    } label: {
      Label(title: { Text("Move Up", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "arrow.up") })
    }
    .disabled(siblings.up(rows) == nil)
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuMoveUp)
    Button {
      if let spot = siblings.down(rows) { model.move(rows, to: spot) }
    } label: {
      Label(title: { Text("Move Down", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "arrow.down") })
    }
    .disabled(siblings.down(rows) == nil)
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuMoveDown)
  }

  private func moving(_ rows: [PageID], _ snapshot: DatabaseSnapshot) -> some View {
    let text = ValueText(shown: snapshot.lookup)
    return Menu {
      ForEach(snapshot.groups) { target in
        Button {
          model.move(rows, from: group, to: target.key)
        } label: {
          Text(verbatim: LayoutWords.title(of: target.key, in: snapshot, text))
        }
        .disabled(target.key == group)
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuGroup(target.key))
      }
    } label: {
      Label(title: { Text("Move to Group", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "rectangle.stack") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuMoveTo)
  }
}

/// The rows a row stands among, which is where Move Up and Move Down move it.
nonisolated struct RowSiblings {
  let rows: [PageID]

  init(rows: [PageID]) {
    self.rows = rows
  }

  init(_ snapshot: DatabaseSnapshot, group: RowGroup.Key?) {
    rows = (group.flatMap { key in snapshot.groups.first { $0.key == key }?.rows } ?? snapshot.rows).map(\.id)
  }

  /// Before the row above the first of the moved ones; nil at the top.
  func up(_ moved: [PageID]) -> ListSpot<PageID>? {
    let moved = Set(moved)
    guard let first = rows.firstIndex(where: moved.contains), first > 0 else { return nil }
    return .before(rows[first - 1])
  }

  func down(_ moved: [PageID]) -> ListSpot<PageID>? {
    let moved = Set(moved)
    guard let last = rows.lastIndex(where: moved.contains), last < rows.count - 1 else { return nil }
    return .after(rows[last + 1])
  }
}

/// Moves rows in time without a drag: by a day or a week, longer or shorter, or off the calendar.
struct LayoutDateMenu: View {
  let rows: [PageID]
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    let dated = snapshot.datedRows().dated.filter { rows.contains($0.id) }
    Menu {
      if dated.isEmpty {
        Button {
          LayoutActions(model).move(rows.map { RowMove(row: $0, day: model.today) }, snapshot)
        } label: {
          Text("Set to Today", tableName: "DatabaseLayouts")
        }
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuDateToday)
      } else {
        ForEach(DateNudge.allCases, id: \.self) { nudge in
          if nudge == .startEarlier || nudge == .removeDate { Divider() }
          Button {
            nudge.apply(to: dated, model, snapshot)
          } label: {
            Text(nudge.title)
          }
          .disabled(!dated.contains { nudge.changes($0) })
          .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuDate(nudge.rawValue))
        }
      }
    } label: {
      Label(title: { Text("Change Dates", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "calendar") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.menuDates)
  }
}

/// One step a row can take in time.
nonisolated enum DateNudge: String, CaseIterable {
  case dayEarlier = "day-earlier"
  case dayLater = "day-later"
  case weekEarlier = "week-earlier"
  case weekLater = "week-later"
  case startEarlier = "start-earlier"
  case startLater = "start-later"
  case endEarlier = "end-earlier"
  case endLater = "end-later"
  case removeDate = "remove"

  var title: LocalizedStringResource {
    switch self {
    case .dayEarlier: LocalizedStringResource("Move a Day Earlier", table: "DatabaseLayouts")
    case .dayLater: LocalizedStringResource("Move a Day Later", table: "DatabaseLayouts")
    case .weekEarlier: LocalizedStringResource("Move a Week Earlier", table: "DatabaseLayouts")
    case .weekLater: LocalizedStringResource("Move a Week Later", table: "DatabaseLayouts")
    case .startEarlier: LocalizedStringResource("Start a Day Earlier", table: "DatabaseLayouts")
    case .startLater: LocalizedStringResource("Start a Day Later", table: "DatabaseLayouts")
    case .endEarlier: LocalizedStringResource("End a Day Earlier", table: "DatabaseLayouts")
    case .endLater: LocalizedStringResource("End a Day Later", table: "DatabaseLayouts")
    case .removeDate: LocalizedStringResource("Remove Date", table: "DatabaseLayouts")
    }
  }

  /// The days a row has after the step; nil when it takes the row's date away. A row never gets shorter than a day.
  func days(of row: DatedRow) -> ClosedRange<CivilDate>? {
    switch self {
    case .dayEarlier: row.first.adding(days: -1)...row.last.adding(days: -1)
    case .dayLater: row.first.adding(days: 1)...row.last.adding(days: 1)
    case .weekEarlier: row.first.adding(days: -7)...row.last.adding(days: -7)
    case .weekLater: row.first.adding(days: 7)...row.last.adding(days: 7)
    case .startEarlier: row.first.adding(days: -1)...row.last
    case .startLater: min(row.first.adding(days: 1), row.last)...row.last
    case .endEarlier: row.first...max(row.last.adding(days: -1), row.first)
    case .endLater: row.first...row.last.adding(days: 1)
    case .removeDate: nil
    }
  }

  func changes(_ row: DatedRow) -> Bool { days(of: row) != row.first...row.last }

  /// Whether the row keeps its length, which a move leaves to the dates it has.
  private var isMove: Bool {
    switch self {
    case .dayEarlier, .dayLater, .weekEarlier, .weekLater: true
    default: false
    }
  }

  @MainActor
  func apply(to rows: [DatedRow], _ model: DatabaseModel, _ snapshot: DatabaseSnapshot) {
    let actions = LayoutActions(model)
    guard self != .removeDate else { return actions.removeDates(of: rows.map(\.id), snapshot) }
    let changes = rows.compactMap { row in changes(row) ? days(of: row).map { (row: row.id, days: $0) } : nil }
    if isMove { actions.move(changes.map { RowMove(row: $0.row, day: $0.days.lowerBound) }, snapshot) } else { actions.setDays(changes, snapshot) }
  }
}
