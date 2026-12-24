import CoreGraphics
import FolioCore
import Foundation

/// Days as distances across a timeline. Days are day numbers, whose fraction is the part of the day that has passed; distances are counted from the leading edge of
/// the content, where the column with the titles comes first.
nonisolated struct TimelineGeometry: Equatable {
  let first: Int
  let dayCount: Int
  let day: CGFloat
  /// The column with the titles.
  let title: CGFloat
  let viewport: CGFloat

  init(_ range: ClosedRange<CivilDate>, _ scale: TimelineScale, viewport: CGFloat, title: CGFloat) {
    first = range.lowerBound.dayNumber
    dayCount = range.upperBound.dayNumber - range.lowerBound.dayNumber + 1
    self.title = title
    self.viewport = viewport
    // The range holds the period that is asked for between its two neighbors. No more than one of them shows at once, so there is always somewhere to scroll to.
    day = max(Self.least(scale), max(viewport - title, 1) * 3 / CGFloat(max(dayCount, 1)))
  }

  /// How much of the viewport is left for days.
  var track: CGFloat { max(viewport - title, 1) }
  var width: CGFloat { title + CGFloat(dayCount) * day }

  func x(_ time: Double) -> CGFloat { title + CGFloat(time - Double(first)) * day }
  func time(at x: CGFloat) -> Double { Double(first) + Double((x - title) / day) }

  /// The day a distance falls on; nil beside the days.
  func date(at x: CGFloat) -> CivilDate? {
    guard x >= title, x < width else { return nil }
    return CivilDate(dayNumber: Int(time(at: x).rounded(.down)))
  }

  /// The time in the middle of the days that show.
  func middle(offset: CGFloat) -> Double { time(at: offset + title + track / 2) }

  /// The offset that brings a time to the middle, as far as the content goes.
  func offset(middle: Double) -> CGFloat { min(max(x(middle) - title - track / 2, 0), max(width - viewport, 0)) }

  /// The time to have in the middle to see some days. Where they do not all fit it is their start that shows.
  func middle(of days: ClosedRange<CivilDate>) -> Double {
    let count = Double(days.upperBound.dayNumber - days.lowerBound.dayNumber + 1)
    return Double(days.lowerBound.dayNumber) + min(count, Double(track / day) * 0.9) / 2
  }

  /// The days that show, in steps of a few points, so that not every bit of scrolling counts as a change.
  func visible(offset: CGFloat) -> ClosedRange<Int> {
    let step = max(Int((12 / day).rounded(.up)), 1)
    let start = Int(time(at: offset + title).rounded(.down))
    let end = Int((time(at: offset + viewport) - 0.001).rounded(.down))
    return (start / step * step)...max(end / step * step, start / step * step)
  }

  /// Where a stretch of days lies among them, cut off at both ends of the range; nil outside of it.
  func span(_ days: ClosedRange<CivilDate>) -> (x: CGFloat, width: CGFloat)? {
    let start = max(days.lowerBound.dayNumber, first)
    let end = min(days.upperBound.dayNumber, first + dayCount - 1)
    guard start <= end else { return nil }
    return (x(Double(start)), CGFloat(end - start + 1) * day)
  }

  static func least(_ scale: TimelineScale) -> CGFloat {
    switch scale {
    case .week: 56
    case .month: 20
    case .quarter: 8
    case .year: 2.5
    }
  }
}

/// How a period of a timeline is stepped through and headed.
nonisolated enum TimelinePeriod {
  static func step(_ scale: TimelineScale, _ count: Int, from day: CivilDate) -> CivilDate {
    switch scale {
    case .week: day.adding(days: 7 * count)
    case .month: day.adding(months: count)
    case .quarter: day.adding(months: 3 * count)
    case .year: day.adding(months: 12 * count)
    }
  }

  /// The months, or for a whole year the years, that head the days.
  static func heads(of range: ClosedRange<CivilDate>, _ scale: TimelineScale) -> [ClosedRange<CivilDate>] {
    var heads = [ClosedRange<CivilDate>]()
    var start = range.lowerBound
    while start <= range.upperBound {
      let next = scale == .year ? start.startOfYear.adding(months: 12) : start.startOfMonth.adding(months: 1)
      // The last day there is has no next one.
      guard next > start else {
        heads.append(start...range.upperBound)
        break
      }
      heads.append(start...min(next.adding(days: -1), range.upperBound))
      start = next
    }
    return heads
  }

  /// The days off, as stretches of days that follow each other.
  static func weekends(in range: ClosedRange<CivilDate>, _ calendar: Calendar = .autoupdatingCurrent) -> [ClosedRange<CivilDate>] {
    var calendar = calendar
    calendar.timeZone = .gmt
    var spans = [ClosedRange<CivilDate>]()
    for number in range.lowerBound.dayNumber...range.upperBound.dayNumber {
      let day = CivilDate(dayNumber: number)
      guard calendar.isDateInWeekend(day.date(in: .gmt)) else { continue }
      if let last = spans.last, last.upperBound.dayNumber == number - 1 { spans[spans.count - 1] = last.lowerBound...day } else { spans.append(day...day) }
    }
    return spans
  }
}

/// A label that stays in sight while the stretch it names is scrolled through.
nonisolated enum TimelineLabel {
  /// How far it moves when so much of it would be hidden, without leaving its stretch.
  static func shift(hidden: CGFloat, label: CGFloat, stretch: CGFloat) -> CGFloat { min(max(hidden, 0), max(stretch - label, 0)) }
}

/// Bars being pulled to other days: by their middle to move them, or one of them by an end.
nonisolated struct TimelinePull: Equatable {
  enum Part {
    case whole, start, end
  }

  let part: Part
  /// The row that was taken, first.
  let rows: [DatedRow]
  /// Where in time it was taken.
  let origin: Double
  private(set) var shift = 0
  /// Let go, and shown until the rows say the same.
  private(set) var isReleased = false

  init(_ part: Part, _ row: DatedRow, with others: [DatedRow] = [], at origin: Double) {
    self.part = part
    rows = [row] + (part == .whole ? others.filter { $0.id != row.id } : [])
    self.origin = origin
  }

  /// Days change one by one, half way from one to the next.
  mutating func move(to time: Double) { shift = Int((time - origin).rounded()) }
  mutating func release() { isReleased = true }

  /// The days a row would have; nil for one that stays. A bar never gets shorter than a day.
  func days(of row: PageID) -> ClosedRange<CivilDate>? {
    guard let row = rows.first(where: { $0.id == row }) else { return nil }
    return switch part {
    case .whole: row.first.adding(days: shift)...row.last.adding(days: shift)
    case .start: min(row.first.adding(days: shift), row.last)...row.last
    case .end: row.first...max(row.last.adding(days: shift), row.first)
    }
  }

  /// The days of the row that was taken.
  var days: ClosedRange<CivilDate>? { rows.first.flatMap { days(of: $0.id) } }

  var changes: [(row: PageID, days: ClosedRange<CivilDate>)] {
    rows.compactMap { row in days(of: row.id).flatMap { $0 == row.first...row.last ? nil : (row.id, $0) } }
  }
}
