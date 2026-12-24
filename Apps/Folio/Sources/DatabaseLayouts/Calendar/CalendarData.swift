import FolioCore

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
