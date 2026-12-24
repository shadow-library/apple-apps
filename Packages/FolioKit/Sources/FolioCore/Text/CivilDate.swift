import Foundation
import ShadowCore

/// A day in the Gregorian calendar with no time zone, stored as `2026-03-09`.
public struct CivilDate: Hashable, Comparable, Sendable, CustomStringConvertible {
  public static let years = 1...9999

  /// Days since 1970-01-01.
  public let dayNumber: Int

  public init?(year: Int, month: Int, day: Int) {
    guard Self.years.contains(year), (1...12).contains(month), day >= 1, day <= Self.days(inMonth: month, of: year) else { return nil }
    dayNumber = Self.dayNumber(year: year, month: month, day: day)
  }

  public init(dayNumber: Int) {
    self.dayNumber = min(max(dayNumber, Self.dayNumber(year: 1, month: 1, day: 1)), Self.dayNumber(year: 9999, month: 12, day: 31))
  }

  public init?(_ text: String) {
    let parts = text.split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0].utf8.count == 4, parts[1].utf8.count == 2, parts[2].utf8.count == 2,
      parts.allSatisfy({ $0.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) } }), let year = Int(parts[0]), let month = Int(parts[1]),
      let day = Int(parts[2])
    else { return nil }
    self.init(year: year, month: month, day: day)
  }

  /// The day an instant falls on in a time zone.
  public init(_ date: Date, in zone: TimeZone) {
    let seconds = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
    self.init(dayNumber: Int((seconds / 86_400).rounded(.down)))
  }

  public var year: Int { fields.year }
  public var month: Int { fields.month }
  public var day: Int { fields.day }

  /// 1 for Monday to 7 for Sunday.
  public var isoWeekday: Int { (((dayNumber + 3) % 7) + 7) % 7 + 1 }

  public var description: String {
    let fields = fields
    return Self.padded(fields.year, 4) + "-" + Self.padded(fields.month, 2) + "-" + Self.padded(fields.day, 2)
  }

  public func adding(days: Int) -> CivilDate { CivilDate(dayNumber: dayNumber + days) }

  /// The same day of a later month, or that month's last day when it is shorter.
  public func adding(months: Int) -> CivilDate {
    let fields = fields
    let total = fields.year * 12 + fields.month - 1 + months
    let year = min(max(Int((Double(total) / 12).rounded(.down)), Self.years.lowerBound), Self.years.upperBound)
    let month = ((total % 12) + 12) % 12 + 1
    return CivilDate(dayNumber: Self.dayNumber(year: year, month: month, day: min(fields.day, Self.days(inMonth: month, of: year))))
  }

  public func startOfWeek(firstWeekday: Int) -> CivilDate { adding(days: -((isoWeekday - firstWeekday + 7) % 7)) }
  public var startOfMonth: CivilDate { adding(days: 1 - day) }
  public var startOfYear: CivilDate { CivilDate(dayNumber: Self.dayNumber(year: year, month: 1, day: 1)) }

  /// The instant this day, at a minute of it, starts in a time zone.
  public func date(minute: Int = 0, in zone: TimeZone) -> Date {
    let local = Double(dayNumber) * 86_400 + Double(minute) * 60
    let guess = Date(timeIntervalSince1970: local - Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: local))))
    return Date(timeIntervalSince1970: local - Double(zone.secondsFromGMT(for: guess)))
  }

  public static func < (lhs: CivilDate, rhs: CivilDate) -> Bool { lhs.dayNumber < rhs.dayNumber }

  public static func days(inMonth month: Int, of year: Int) -> Int {
    switch month {
    case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
    case 4, 6, 9, 11: 30
    default: 31
    }
  }

  private var fields: (year: Int, month: Int, day: Int) {
    let shifted = dayNumber + 719_468
    let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
    let dayOfEra = shifted - era * 146_097
    let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
    let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let marchMonth = (5 * dayOfYear + 2) / 153
    let month = marchMonth < 10 ? marchMonth + 3 : marchMonth - 9
    return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * marchMonth + 2) / 5 + 1)
  }

  private static func dayNumber(year: Int, month: Int, day: Int) -> Int {
    let shifted = month <= 2 ? year - 1 : year
    let era = (shifted >= 0 ? shifted : shifted - 399) / 400
    let yearOfEra = shifted - era * 400
    let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
    return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
  }

  private static func padded(_ number: Int, _ width: Int) -> String {
    let text = String(number)
    return String(repeating: "0", count: max(width - text.count, 0)) + text
  }
}

extension CivilDate: StoredValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(description) }
}

/// A day, a day with a time, or a range of either. Times are the clock's, with no zone: nine o'clock stays nine o'clock wherever the owner is.
public struct DateValue: Hashable, Sendable, Comparable {
  public static let minutes = 0..<(24 * 60)

  public var start: CivilDate
  public var startMinute: Int?
  public var end: CivilDate?
  public var endMinute: Int?

  public init(_ start: CivilDate, minute: Int? = nil, end: CivilDate? = nil, endMinute: Int? = nil) {
    self.start = start
    startMinute = minute.flatMap { Self.minutes.contains($0) ? $0 : nil }
    self.end = end
    self.endMinute = end == nil ? nil : endMinute.flatMap { Self.minutes.contains($0) ? $0 : nil }
  }

  public var lastDay: CivilDate { max(end ?? start, start) }
  public var hasTime: Bool { startMinute != nil }

  /// `2026-03-09`, `2026-03-09T09:30`, and a range as two of them with `/` between.
  public var text: String {
    let first = Self.text(start, startMinute)
    return end.map { first + "/" + Self.text($0, endMinute) } ?? first
  }

  public init?(_ text: String) {
    let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
    guard let first = parts.first, let start = Self.parse(first) else { return nil }
    guard parts.count == 2 else {
      self.init(start.day, minute: start.minute)
      return
    }
    guard let end = Self.parse(parts[1]) else { return nil }
    self.init(start.day, minute: start.minute, end: end.day, endMinute: end.minute)
  }

  public static func < (lhs: DateValue, rhs: DateValue) -> Bool {
    (lhs.start, lhs.startMinute ?? -1, lhs.lastDay, lhs.endMinute ?? -1) < (rhs.start, rhs.startMinute ?? -1, rhs.lastDay, rhs.endMinute ?? -1)
  }

  private static func text(_ day: CivilDate, _ minute: Int?) -> String {
    guard let minute else { return day.description }
    let (hours, minutes) = (minute / 60, minute % 60)
    return "\(day)T\(hours < 10 ? "0" : "")\(hours):\(minutes < 10 ? "0" : "")\(minutes)"
  }

  private static func parse(_ text: Substring) -> (day: CivilDate, minute: Int?)? {
    let parts = text.split(separator: "T", maxSplits: 1, omittingEmptySubsequences: false)
    guard let first = parts.first, let day = CivilDate(String(first)) else { return nil }
    guard parts.count == 2 else { return (day, nil) }
    let time = parts[1].split(separator: ":", omittingEmptySubsequences: false)
    guard time.count == 2, time[0].count == 2, time[1].count == 2, let hour = Int(time[0]), let minute = Int(time[1]), (0..<24).contains(hour), (0..<60).contains(minute) else {
      return nil
    }
    return (day, hour * 60 + minute)
  }
}

extension DateValue: StoredValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(text) }
}
