import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("RecurrenceDays", TestTimeLimit.standard)
struct RecurrenceDaysTests {
  private static func days(_ rule: RecurrenceRule, _ from: String, _ to: String) -> [String] { rule.occurrences(in: .on(from)...(.on(to))).map(\.description) }

  @Test func shouldComeBackToTheDayOfTheMonth() {
    let rule = RecurrenceRule(.monthly, start: .on("2025-12-31"))
    #expect(Self.days(rule, "2025-01-01", "2026-05-31") == ["2025-12-31", "2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31"])
    #expect(rule.next(after: .on("2026-02-28")) == .on("2026-03-31"))
    #expect(Self.days(RecurrenceRule(.monthly, every: 3, start: .on("2027-11-30")), "2027-11-30", "2028-09-01") == ["2027-11-30", "2028-02-29", "2028-05-30", "2028-08-30"])
  }

  @Test func shouldTakeTheLastDayOfFebruaryInACommonYear() {
    let rule = RecurrenceRule(.yearly, start: .on("2024-02-29"))
    #expect(Self.days(rule, "2024-01-01", "2029-01-01") == ["2024-02-29", "2025-02-28", "2026-02-28", "2027-02-28", "2028-02-29"])
    #expect(rule.isDue(on: .on("2027-02-28")) && !rule.isDue(on: .on("2028-02-28")))
  }

  @Test func shouldCountWeeksFromTheOneItStartsIn() {
    // The start is a Thursday, so the Monday before it is not due.
    let rule = RecurrenceRule(.weekly, every: 2, weekdays: [1, 4, 7], start: .on("2026-03-12"))
    #expect(Self.days(rule, "2026-03-01", "2026-04-05") == ["2026-03-12", "2026-03-15", "2026-03-23", "2026-03-26", "2026-03-29"])
    #expect(rule.latest(onOrBefore: .on("2026-03-22")) == .on("2026-03-15") && rule.latest(onOrBefore: .on("2026-03-11")) == nil)
    #expect(Self.days(RecurrenceRule(.weekly, start: .on("2026-03-12")), "2026-03-01", "2026-03-31") == ["2026-03-12", "2026-03-19", "2026-03-26"])
  }

  @Test func shouldStopAtItsEndAndWhilePaused() {
    var rule = RecurrenceRule(.daily, every: 3, start: .on("2026-03-01"), end: .on("2026-03-09"))
    #expect(Self.days(rule, "2026-02-01", "2026-04-01") == ["2026-03-01", "2026-03-04", "2026-03-07"])
    #expect(rule.next(after: .on("2026-03-07")) == nil && rule.latest(onOrBefore: .on("2026-05-01")) == .on("2026-03-07"))
    rule.isPaused = true
    #expect(rule.next(after: .on("2026-01-01")) == nil && rule.latest(onOrBefore: .on("2026-03-07")) == nil && !rule.isDue(on: .on("2026-03-04")))
    #expect(Self.days(RecurrenceRule(.daily, start: .on("2026-03-09"), end: .on("2026-03-01")), "2026-01-01", "2026-12-31").isEmpty)
  }

  @Test func shouldEndWithTheCalendar() {
    for frequency in RecurrenceFrequency.allCases {
      let rule = RecurrenceRule(frequency, every: 366, start: .on("9998-12-31"))
      #expect(rule.occurrences(in: .on("9998-01-01")...(.on("9999-12-31"))).count <= 2)
      #expect(rule.next(after: .on("9999-12-31")) == nil)
    }
    #expect(RecurrenceRule(.daily, start: .on("0001-01-01")).occurrences(in: .on("0001-01-01")...(.on("9999-12-31")), limit: 10).count == 10)
  }

  @Test func shouldAgreeWithCountingDayByDay() throws {
    try forAll(iterations: 150) { generator in
      let start = CivilDate(dayNumber: generator.int(in: 15_000...25_000))
      let frequency = generator.pick(from: RecurrenceFrequency.allCases)
      let weekdays = (1...7).filter { _ in generator.chance(0.4) }
      let end = generator.chance(0.3) ? start.adding(days: generator.int(in: 0...900)) : nil
      let rule = RecurrenceRule(frequency, every: generator.int(in: 1...5), weekdays: weekdays, start: start, end: end)
      let range = start.adding(days: -40)...start.adding(days: 1200)
      let expected = (range.lowerBound.dayNumber...range.upperBound.dayNumber).map { CivilDate(dayNumber: $0) }.filter { Self.isDue($0, rule) }
      try #require(rule.occurrences(in: range, limit: .max) == expected)
      for _ in 0..<20 {
        let day = start.adding(days: generator.int(in: -40...1100))
        try #require(rule.latest(onOrBefore: day) == expected.last { $0 <= day })
        try #require(rule.isDue(on: day) == expected.contains(day))
        if let next = expected.first(where: { $0 > day }) { try #require(rule.next(after: day) == next) }
      }
    }
  }

  /// The rule said the slow way.
  private static func isDue(_ day: CivilDate, _ rule: RecurrenceRule) -> Bool {
    guard day >= rule.start, rule.end.map({ day <= $0 }) ?? true else { return false }
    let months = (day.year - rule.start.year) * 12 + day.month - rule.start.month
    let isDayOfMonth = day.day == min(rule.start.day, CivilDate.days(inMonth: day.month, of: day.year))
    switch rule.frequency {
    case .daily: return (day.dayNumber - rule.start.dayNumber) % rule.interval == 0
    case .weekly:
      let weeks = (day.startOfWeek(firstWeekday: 1).dayNumber - rule.start.startOfWeek(firstWeekday: 1).dayNumber) / 7
      return weeks % rule.interval == 0 && (rule.weekdays.isEmpty ? [rule.start.isoWeekday] : rule.weekdays).contains(day.isoWeekday)
    case .monthly: return months % rule.interval == 0 && isDayOfMonth
    case .yearly: return months % (12 * rule.interval) == 0 && isDayOfMonth
    }
  }
}
