import Foundation
import MemoirCore
import Testing

@testable import Memoir

@Suite("QuestCalendar", TestTimeLimit.quick)
struct QuestCalendarTests {
  nonisolated struct Expected: Sendable, CustomTestStringConvertible {
    let identifier: Calendar.Identifier
    let year: Int
    let month: Int
    let day: Int

    var testDescription: String { "\(identifier)" }
  }

  nonisolated static let sunday = LocalDate(year: 2026, month: 11, day: 29)!
  nonisolated static let zones = ["UTC", "Pacific/Kiritimati", "Pacific/Pago_Pago", "America/New_York"].compactMap(TimeZone.init(identifier:))

  nonisolated static let expectations = [
    Expected(identifier: .gregorian, year: 2026, month: 11, day: 29),
    Expected(identifier: .buddhist, year: 2569, month: 11, day: 29),
    Expected(identifier: .japanese, year: 8, month: 11, day: 29),
    Expected(identifier: .hebrew, year: 5787, month: 3, day: 19),
  ]

  @Test("should show a civil day as the same Sunday in the user's calendar", arguments: expectations, zones)
  func showsTheSameDayInTheUsersCalendar(expected: Expected, zone: TimeZone) {
    var calendar = Calendar(identifier: expected.identifier)
    calendar.timeZone = zone
    let components = calendar.dateComponents([.year, .month, .day, .weekday], from: QuestCalendar.date(Self.sunday, in: zone))
    #expect(components.year == expected.year && components.month == expected.month && components.day == expected.day)
    #expect(components.weekday == 1, "29 November 2026 is a Sunday in every calendar")
  }

  @Test(
    "should name the weekday and the year the user's calendar counts",
    arguments: [
      ("th_TH@calendar=buddhist", "2569"), ("en_US@calendar=japanese", "Reiwa"), ("he_IL@calendar=hebrew", "5787"),
    ])
  func formatsInTheUsersCalendar(identifier: String, marker: String) throws {
    let locale = Locale(identifier: identifier)
    var calendar = locale.calendar
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let text = QuestCalendar.date(Self.sunday, in: calendar.timeZone).formatted(
      Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.abbreviated).year())
    #expect(text.contains(marker), "\(text)")
    #expect(calendar.component(.weekday, from: QuestCalendar.date(Self.sunday, in: calendar.timeZone)) == 1)
  }

  @Test(
    "should read a whole month only in a calendar whose month it is", arguments: [(Calendar.Identifier.gregorian, true), (.buddhist, true), (.japanese, true), (.hebrew, false)])
  func recognisesAWholeMonth(identifier: Calendar.Identifier, expected: Bool) throws {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let first = try #require(LocalDate(year: 2026, month: 11, day: 1))
    let last = try #require(LocalDate(year: 2026, month: 11, day: 30))
    #expect(QuestCalendar.isWholeMonth(from: first, through: last, in: calendar) == expected)
    #expect(!QuestCalendar.isWholeMonth(from: first, through: Self.sunday, in: calendar))
  }

  @Test("should keep a minute of the day through the round trip in any zone and calendar", arguments: zones)
  func roundTripsAMinute(zone: TimeZone) {
    for minute in [0, 59, 7 * 60 + 30, 12 * 60, 23 * 60 + 59] {
      #expect(QuestCalendar.minute(of: QuestCalendar.time(minute, in: zone), in: zone) == minute)
    }
  }

  @Test("should order a week from the account's first day")
  func ordersAWeek() {
    #expect(QuestCalendar.week(from: .monday).first == .monday && QuestCalendar.week(from: .monday).last == .sunday)
    #expect(QuestCalendar.week(from: .sunday).first == .sunday && QuestCalendar.week(from: .sunday).last == .saturday)
    #expect(QuestCalendar.week(from: .saturday).map(\.rawValue) == [6, 7, 1, 2, 3, 4, 5])
  }
}
