import CoreGraphics
import FolioCore

/// The weeks of a calendar in points, counted from the leading edge and the top of the first week.
nonisolated struct CalendarGeometry: Equatable {
  let width: CGFloat
  let weekHeight: CGFloat
  /// The line with the number of the day.
  let head: CGFloat
  let lane: CGFloat
  let weekCount: Int

  var column: CGFloat { width / 7 }
  var height: CGFloat { weekHeight * CGFloat(weekCount) }

  /// How many lanes show when there are so many. When they do not all fit, the last line says how many are left out.
  func shownLanes(of count: Int) -> Int {
    let room = max(Int((weekHeight - head - Self.margin) / lane), 0)
    return count <= room ? count : max(room - 1, 0)
  }

  func frame(columns: ClosedRange<Int>, lane index: Int) -> CGRect {
    CGRect(x: CGFloat(columns.lowerBound) * column, y: head + CGFloat(index) * lane, width: CGFloat(columns.count) * column, height: lane)
  }

  /// The place of a day among all days shown; nil outside of them.
  func index(at point: CGPoint) -> Int? {
    guard column > 0, weekHeight > 0, point.x >= 0, point.y >= 0 else { return nil }
    let (day, week) = (Int(point.x / column), Int(point.y / weekHeight))
    return day < 7 && week < weekCount ? week * 7 + day : nil
  }

  /// The height a week needs to show all its lanes.
  static func height(lanes: Int, head: CGFloat, lane: CGFloat) -> CGFloat { head + CGFloat(lanes) * lane + margin }

  static let margin: CGFloat = 4
}

/// A row and the day it is to start on.
nonisolated struct RowMove: Hashable {
  let row: PageID
  let day: CivilDate
}

/// What dropping rows on a day does to their dates.
nonisolated enum CalendarMove {
  /// A row that was taken by one of its middle days keeps that day under the pointer, and the rows that come with it move by as many days. Rows without a date go
  /// where they are dropped.
  static func moves(_ rows: [PageID], dates: [PageID: DatedRow], from origin: CivilDate?, to day: CivilDate) -> [RowMove] {
    let grabbed = rows.lazy.compactMap { dates[$0] }.first
    let shift: Int
    if let grabbed, let origin, origin >= grabbed.first, origin <= grabbed.last {
      shift = day.dayNumber - origin.dayNumber
    } else {
      shift = grabbed.map { day.dayNumber - $0.first.dayNumber } ?? 0
    }
    return rows.compactMap { row in
      guard let dated = dates[row] else { return RowMove(row: row, day: day) }
      return shift == 0 ? nil : RowMove(row: row, day: dated.first.adding(days: shift))
    }
  }
}

nonisolated enum CalendarMode: CaseIterable, Hashable {
  case month, week

  /// The day a step leads to, forward or back.
  func day(_ step: Int, from day: CivilDate) -> CivilDate {
    switch self {
    case .month: day.startOfMonth.adding(months: step)
    case .week: day.adding(days: 7 * step)
    }
  }
}
