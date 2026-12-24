import ShadowCore

/// Rows on the days of a month or a week, week by week, with rows that last several days as bars in lanes that never overlap.
public struct CalendarLayout: Sendable, Equatable {
  /// The part of a row that falls into one week.
  public struct Bar: Sendable, Equatable, Identifiable {
    public let row: PageID
    public let lane: Int
    /// Columns of the week, 0 for its first day.
    public let columns: ClosedRange<Int>
    public let startsEarlier: Bool
    public let endsLater: Bool
    /// Minutes since midnight on the row's first day; nil for a whole day.
    public let startMinute: Int?

    public var id: PageID { row }
  }

  public struct Week: Sendable, Equatable, Identifiable {
    /// Always seven.
    public let days: [CivilDate]
    /// By lane inside a day, the longest of those that start together first.
    public let bars: [Bar]
    public let laneCount: Int

    public var id: CivilDate { days[0] }

    /// The rows on a day, top lane first.
    public func rows(on column: Int) -> [PageID] { bars.filter { $0.columns.contains(column) }.sorted { $0.lane < $1.lane }.map(\.row) }

    /// For each day, how many rows do not fit when only so many lanes are drawn.
    public func hiddenCounts(showing lanes: Int) -> [Int] { days.indices.map { column in bars.count { $0.lane >= lanes && $0.columns.contains(column) } } }
  }

  /// The month or week shown; days of `weeks` outside it belong to its neighbors.
  public let period: ClosedRange<CivilDate>
  public let weeks: [Week]
  public let undated: [PageID]

  /// The weeks a day's month touches.
  public static func month(of day: CivilDate, firstWeekday: Int, _ rows: DatedRows) -> CalendarLayout {
    let first = day.startOfMonth
    let last = first.adding(days: CivilDate.days(inMonth: first.month, of: first.year) - 1)
    return CalendarLayout(first...last, firstWeekday: firstWeekday, rows)
  }

  public static func week(of day: CivilDate, firstWeekday: Int, _ rows: DatedRows) -> CalendarLayout {
    let first = day.startOfWeek(firstWeekday: firstWeekday)
    return CalendarLayout(first...first.adding(days: 6), firstWeekday: firstWeekday, rows)
  }

  private init(_ period: ClosedRange<CivilDate>, firstWeekday: Int, _ rows: DatedRows) {
    self.period = period
    undated = rows.undated
    let start = period.lowerBound.startOfWeek(firstWeekday: firstWeekday).dayNumber
    let sorted = rows.dated.enumerated().sorted { first, second in
      let (left, right) = (first.element, second.element)
      return (left.first, -left.dayCount, left.startMinute ?? -1, first.offset) < (right.first, -right.dayCount, right.startMinute ?? -1, second.offset)
    }.map(\.element)
    weeks = stride(from: start, through: period.upperBound.dayNumber, by: 7).map { Self.week(from: $0, sorted) }
  }

  private static func week(from start: Int, _ rows: [DatedRow]) -> Week {
    let shown = rows.filter { $0.first.dayNumber < start + 7 && $0.last.dayNumber >= start }
    let spans = shown.map { max($0.first.dayNumber - start, 0)...min($0.last.dayNumber - start, 6) }
    let (lanes, count) = LanePacking.lanes(of: spans)
    let bars = shown.indices.map { index in
      let row = shown[index]
      return Bar(
        row: row.id, lane: lanes[index], columns: spans[index], startsEarlier: row.first.dayNumber < start, endsLater: row.last.dayNumber >= start + 7,
        startMinute: row.startMinute)
    }
    return Week(days: (0..<7).map { CivilDate(dayNumber: start + $0) }, bars: bars, laneCount: count)
  }
}
