import ShadowCore

/// Rows as bars on an axis of days. Positions are whole days from the start of `range`; a screen multiplies them by the width of a day.
public struct TimelineLayout: Sendable, Equatable {
  public enum Lanes: Hashable, Sendable {
    /// Rows share a lane where their days allow it.
    case shared
    /// Each row has the lane of its place among the rows that have a date.
    case separate
  }

  public struct Tick: Sendable, Equatable, Identifiable {
    public let day: CivilDate
    public let offset: Int
    /// The start of a larger part: a week among days, a month among weeks, a year among months.
    public let isMajor: Bool

    public var id: CivilDate { day }
  }

  /// The part of a row inside `range`.
  public struct Bar: Sendable, Equatable, Identifiable {
    public let row: PageID
    public let lane: Int
    public let offset: Int
    /// At least one.
    public let dayCount: Int
    public let startsEarlier: Bool
    public let endsLater: Bool

    public var id: PageID { row }
  }

  public let scale: TimelineScale
  public let range: ClosedRange<CivilDate>
  public let ticks: [Tick]
  public let bars: [Bar]
  public let laneCount: Int
  /// Rows that end before `range` and start after it, for the arrows that lead to them.
  public let earlier: [DatedRow]
  public let later: [DatedRow]
  public let undated: [PageID]

  public var dayCount: Int { range.upperBound.dayNumber - range.lowerBound.dayNumber + 1 }

  /// The days a scale shows around a day: its week, month, quarter or year with the one before and the one after.
  public static func range(of scale: TimelineScale, around day: CivilDate, firstWeekday: Int) -> ClosedRange<CivilDate> {
    let start: CivilDate
    let months: Int
    switch scale {
    case .week:
      start = day.startOfWeek(firstWeekday: firstWeekday)
      return start.adding(days: -7)...start.adding(days: 13)
    case .month: (start, months) = (day.startOfMonth, 1)
    case .quarter: (start, months) = (day.startOfMonth.adding(months: -((day.month - 1) % 3)), 3)
    case .year: (start, months) = (day.startOfYear, 12)
    }
    let first = start.adding(months: -months)
    return first...max(start.adding(months: 2 * months).adding(days: -1), first)
  }

  public init(_ rows: DatedRows, scale: TimelineScale, around day: CivilDate, firstWeekday: Int, lanes: Lanes = .separate) {
    self.init(rows, scale: scale, range: Self.range(of: scale, around: day, firstWeekday: firstWeekday), firstWeekday: firstWeekday, lanes: lanes)
  }

  public init(_ rows: DatedRows, scale: TimelineScale, range: ClosedRange<CivilDate>, firstWeekday: Int, lanes: Lanes = .separate) {
    self.scale = scale
    self.range = range
    undated = rows.undated
    earlier = rows.dated.filter { $0.last < range.lowerBound }
    later = rows.dated.filter { $0.first > range.upperBound }
    ticks = Self.ticks(in: range, scale, firstWeekday: firstWeekday)
    let start = range.lowerBound.dayNumber
    let shown = rows.dated.enumerated().filter { $0.element.last >= range.lowerBound && $0.element.first <= range.upperBound }
    let placed: [Int: Int]
    switch lanes {
    case .separate:
      placed = Dictionary(uniqueKeysWithValues: rows.dated.indices.map { ($0, $0) })
      laneCount = rows.dated.count
    case .shared:
      let sorted = shown.sorted { ($0.element.first, -$0.element.dayCount, $0.offset) < ($1.element.first, -$1.element.dayCount, $1.offset) }
      let packed = LanePacking.lanes(of: sorted.map { $0.element.first.dayNumber...$0.element.last.dayNumber })
      placed = Dictionary(uniqueKeysWithValues: zip(sorted.map(\.offset), packed.lanes))
      laneCount = packed.count
    }
    bars = shown.map { index, row in
      let first = max(row.first, range.lowerBound)
      let last = min(row.last, range.upperBound)
      return Bar(
        row: row.id, lane: placed[index] ?? 0, offset: first.dayNumber - start, dayCount: last.dayNumber - first.dayNumber + 1, startsEarlier: row.first < range.lowerBound,
        endsLater: row.last > range.upperBound)
    }
  }

  /// Nil for a day outside `range`.
  public func offset(of day: CivilDate) -> Int? { range.contains(day) ? day.dayNumber - range.lowerBound.dayNumber : nil }

  private static func ticks(in range: ClosedRange<CivilDate>, _ scale: TimelineScale, firstWeekday: Int) -> [Tick] {
    (range.lowerBound.dayNumber...range.upperBound.dayNumber).compactMap { number in
      let day = CivilDate(dayNumber: number)
      let startsWeek = day.isoWeekday == firstWeekday
      let (isMajor, isTick) =
        switch scale {
        case .week: (startsWeek, true)
        case .month, .quarter: (day.day == 1, startsWeek || day.day == 1)
        case .year: (day.day == 1 && day.month == 1, day.day == 1)
        }
      return isTick ? Tick(day: day, offset: number - range.lowerBound.dayNumber, isMajor: isMajor) : nil
    }
  }
}
