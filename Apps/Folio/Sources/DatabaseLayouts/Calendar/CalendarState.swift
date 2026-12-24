import FolioCore
import Observation
import ShadowDesignSystem
import SwiftUI

/// The rows of a calendar for the days it shows, worked out once for each change.
struct CalendarData {
  let layout: CalendarLayout
  let dates: [PageID: DatedRow]
  let rows: [PageID: DatabaseRow]
  /// The color of the group a row is in, for views that group.
  let colors: [PageID: FolioColor]

  init(_ snapshot: DatabaseSnapshot, mode: CalendarMode, around day: CivilDate, firstWeekday: Int) {
    let dated = snapshot.datedRows()
    layout =
      switch mode {
      case .month: .month(of: day, firstWeekday: firstWeekday, dated)
      case .week: .week(of: day, firstWeekday: firstWeekday, dated)
      }
    dates = Dictionary(dated.dated.map { ($0.id, $0) }) { first, _ in first }
    rows = Dictionary(snapshot.rows.map { ($0.id, $0) }) { first, _ in first }
    colors = snapshot.rowColors
  }

  /// All rows on a day, in the order of their lanes.
  func rows(on day: CivilDate) -> [DatabaseRow] {
    guard let week = layout.weeks.first(where: { $0.days.contains(day) }), let column = week.days.firstIndex(of: day) else { return [] }
    return week.rows(on: column).compactMap { rows[$0] }
  }
}

nonisolated extension DatabaseSnapshot {
  /// The color of the first group each row stands in.
  var rowColors: [PageID: FolioColor] {
    var colors = [PageID: FolioColor]()
    for group in groups {
      guard let color = color(of: group.key) else { continue }
      for row in group.rows where colors[row.id] == nil { colors[row.id] = color }
    }
    return colors
  }
}

/// A calendar on screen: the days it shows, the one that is chosen, and what is dragged over it.
@MainActor
@Observable
final class CalendarState {
  let scroll = ScrollDriver()
  let week = LayoutWeek()
  /// A day of the month or week that shows; nil stays with today.
  var day: CivilDate?
  /// The mode chosen here, which the view takes over unless it is locked.
  var mode: CalendarMode?
  var chosen: CivilDate?
  /// The day whose rows are listed beside it.
  var opened: CivilDate?
  var showsUndated = false
  /// The day a drop would hit.
  private(set) var target: CivilDate?
  /// Whether a drop would take the date away.
  var dropsDate = false

  @ObservationIgnored var geometry = CalendarGeometry(width: 0, weekHeight: 0, head: 0, lane: 1, weekCount: 0)
  @ObservationIgnored private var origin: (drag: Int, day: CivilDate)?
  @ObservationIgnored private var cached: (snapshot: DatabaseSnapshot, mode: CalendarMode, day: CivilDate, firstWeekday: Int, data: CalendarData)?

  /// Another view starts from its own settings; the day that shows stays.
  func reset() {
    mode = nil
    opened = nil
    showsUndated = false
  }

  func data(_ snapshot: DatabaseSnapshot, _ mode: CalendarMode, _ day: CivilDate) -> CalendarData {
    let start = week.start
    if let cached, cached.mode == mode, cached.day == day, cached.firstWeekday == start, cached.snapshot == snapshot { return cached.data }
    let data = CalendarData(snapshot, mode: mode, around: day, firstWeekday: start)
    cached = (snapshot, mode, day, start, data)
    return data
  }

  func drag(at point: CGPoint, _ model: DatabaseModel, _ layout: CalendarLayout) -> Bool {
    guard LayoutDrag.shared.rows(in: model.database) != nil else { return false }
    let update = { @MainActor [self] in
      let day = geometry.index(at: scroll.content(at: point)).map { layout.weeks[$0 / 7].days[$0 % 7] }
      if let day, origin?.drag != LayoutDrag.shared.number { origin = (LayoutDrag.shared.number, day) }
      if day != target { target = day }
    }
    update()
    scroll.follow(point, .vertical, update)
    return target != nil
  }

  func stopDragging() {
    scroll.stop()
    if target != nil { target = nil }
  }

  func drop(_ model: DatabaseModel, _ snapshot: DatabaseSnapshot, _ dates: [PageID: DatedRow]) -> Bool {
    guard let target, let (rows, _) = LayoutDrag.shared.rows(in: model.database) else { return false }
    let from = origin.flatMap { $0.drag == LayoutDrag.shared.number ? $0.day : nil }
    LayoutActions(model).move(CalendarMove.moves(rows, dates: dates, from: from, to: target), snapshot)
    return true
  }
}
