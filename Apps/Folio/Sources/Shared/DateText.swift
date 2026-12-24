import FolioCore
import Foundation

/// Dates and times in the owner's own format. A `DateValue` has no time zone: nine o'clock stays nine o'clock wherever the device is.
nonisolated enum DateText {
  static func string(_ value: DateValue, today: CivilDate? = nil, locale: Locale = .current) -> String {
    let start = part(value.start, value.startMinute, today: today, locale: locale)
    guard let end = value.end else {
      guard let minute = value.endMinute else { return start }
      return "\(start) – \(time(minute, locale: locale))"
    }
    if end == value.start, let minute = value.endMinute { return "\(start) – \(time(minute, locale: locale))" }
    return "\(start) – \(part(end, value.endMinute, today: today, locale: locale))"
  }

  static func day(_ day: CivilDate, today: CivilDate? = nil, locale: Locale = .current) -> String {
    let date = day.date(in: .gmt)
    if let today, abs(day.dayNumber - today.dayNumber) <= 1 {
      switch day.dayNumber - today.dayNumber {
      case 0: return String(localized: "Today", table: "Shared")
      case 1: return String(localized: "Tomorrow", table: "Shared")
      default: return String(localized: "Yesterday", table: "Shared")
      }
    }
    var style = Date.FormatStyle(locale: locale, timeZone: .gmt).day().month(.abbreviated)
    if today.map({ $0.year != day.year }) ?? true { style = style.year() }
    return date.formatted(style)
  }

  static func time(_ minute: Int, locale: Locale = .current) -> String {
    Date(timeIntervalSince1970: TimeInterval(minute * 60)).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt))
  }

  private static func part(_ day: CivilDate, _ minute: Int?, today: CivilDate?, locale: Locale) -> String {
    let text = self.day(day, today: today, locale: locale)
    return minute.map { "\(text), \(time($0, locale: locale))" } ?? text
  }
}
