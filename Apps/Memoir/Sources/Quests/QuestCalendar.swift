import Foundation
import MemoirCore

/// Civil days and minutes of the day as dates the locale's formats can show. A day is placed at noon, so a daylight-saving change never moves it to another
/// day, and a minute on 1 January 2001, a day with no clock change. Both are built in the Gregorian calendar, which `LocalDate` counts in; the user's own
/// calendar only formats them.
nonisolated enum QuestCalendar {
  static func gregorian(in timeZone: TimeZone = .current) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar
  }

  static func date(_ day: LocalDate, in timeZone: TimeZone = .current) -> Date {
    gregorian(in: timeZone).date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .distantPast
  }

  static func time(_ minute: Int, in timeZone: TimeZone = .current) -> Date {
    gregorian(in: timeZone).date(from: DateComponents(year: 2001, month: 1, day: 1, hour: minute / 60, minute: minute % 60)) ?? .distantPast
  }

  static func minute(of date: Date, in timeZone: TimeZone = .current) -> Int {
    let components = gregorian(in: timeZone).dateComponents([.hour, .minute], from: date)
    return (components.hour ?? 0) * 60 + (components.minute ?? 0)
  }

  /// `Calendar.weekdaySymbols` count from Sunday; `LocalDate.Weekday` from Monday.
  static func symbolIndex(_ weekday: LocalDate.Weekday) -> Int {
    weekday.rawValue % 7
  }

  /// The week's days in order from the account's first day of the week.
  static func week(from start: LocalDate.Weekday) -> [LocalDate.Weekday] {
    (0..<7).compactMap { LocalDate.Weekday(rawValue: (start.rawValue - 1 + $0) % 7 + 1) }
  }

  /// Whether the days from `first` through `last` are exactly one month of the calendar that formats them, which a Gregorian month is not in every calendar.
  static func isWholeMonth(from first: LocalDate, through last: LocalDate, in calendar: Calendar = .autoupdatingCurrent) -> Bool {
    let start = calendar.dateComponents([.day], from: date(first, in: calendar.timeZone))
    let end = date(last, in: calendar.timeZone)
    guard start.day == 1, let days = calendar.range(of: .day, in: .month, for: end) else { return false }
    return calendar.component(.day, from: end) == days.count && calendar.isDate(date(first, in: calendar.timeZone), equalTo: end, toGranularity: .month)
  }
}
