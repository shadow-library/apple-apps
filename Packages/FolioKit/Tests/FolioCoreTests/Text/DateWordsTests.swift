import Foundation
import Testing

@testable import FolioCore

@Suite("Dates in words", TestTimeLimit.quick)
struct DateWordsTests {
  /// A Wednesday.
  private static let today = "2026-03-11"

  private func read(_ text: String, today: String = Self.today, locale: String = "en_US") throws -> String? {
    DateWords(today: try #require(CivilDate(today)), locale: Locale(identifier: locale)).date(in: text)?.text
  }

  @Test(
    "should read a day near today",
    arguments: [
      ("today", "2026-03-11"), ("Tomorrow", "2026-03-12"), ("yesterday", "2026-03-10"), ("in 3 days", "2026-03-14"), ("3 days", "2026-03-14"), ("2 weeks ago", "2026-02-25"),
      ("in a month", "2026-04-11"), ("next week", "2026-03-18"), ("next month", "2026-04-11"), ("last year", "2025-03-11"), ("in two weeks", "2026-03-25"),
    ])
  func shouldReadNearDays(_ text: String, _ day: String) throws {
    #expect(try read(text) == day)
  }

  @Test(
    "should read a weekday",
    arguments: [
      ("friday", "2026-03-13"), ("fri", "2026-03-13"), ("wed", "2026-03-18"), ("mon", "2026-03-16"), ("next friday", "2026-03-20"), ("this friday", "2026-03-13"),
      ("on friday", "2026-03-13"), ("last friday", "2026-03-06"), ("last wednesday", "2026-03-04"), ("next sunday", "2026-03-22"),
    ])
  func shouldReadWeekdays(_ text: String, _ day: String) throws {
    #expect(try read(text) == day)
  }

  @Test(
    "should read a month with a day",
    arguments: [
      ("mar 9", "2026-03-09"), ("9 march", "2026-03-09"), ("March 9th, 2027", "2027-03-09"), ("jan 5", "2026-01-05"), ("dec 1", "2026-12-01"), ("oct 1", "2026-10-01"),
      ("nov 30 2025", "2025-11-30"), ("sept. 3", "2026-09-03"), ("the 4th of july", "2026-07-04"), ("feb 29", "2028-02-29"), ("3/9", "2026-03-09"), ("3/9/27", "2027-03-09"),
      ("25/12", "2026-12-25"), ("9.3.", "2026-03-09"), ("9.3.2027", "2027-03-09"), ("2026-07-01", "2026-07-01"),
    ])
  func shouldReadMonths(_ text: String, _ day: String) throws {
    #expect(try read(text) == day)
  }

  @Test("should take a day without a year from not long ago or ahead")
  func shouldTakeNearestYear() throws {
    #expect(try read("dec 20") == "2026-12-20")
    #expect(try read("dec 20", today: "2026-01-05") == "2025-12-20")
    #expect(try read("dec 5", today: "2026-01-15") == "2026-12-05")
    #expect(try read("jan 2", today: "2026-12-24") == "2027-01-02")
  }

  @Test(
    "should read a time beside a day",
    arguments: [
      ("tomorrow 9am", "2026-03-12T09:00"), ("friday at 14:30", "2026-03-13T14:30"), ("9:30 pm", "2026-03-11T21:30"), ("mar 9 at 5", "2026-03-09T05:00"),
      ("noon tomorrow", "2026-03-12T12:00"), ("12am", "2026-03-11T00:00"), ("12 pm today", "2026-03-11T12:00"), ("9 a.m. friday", "2026-03-13T09:00"),
    ])
  func shouldReadTimes(_ text: String, _ value: String) throws {
    #expect(try read(text) == value)
  }

  @Test("should find no date in other words", arguments: ["", "ma", "march", "plan", "13/32", "feb 30", "25:00", "13pm", "today today", "mar", "9", "next", "in days", "1.5"])
  func shouldRefuseOtherWords(_ text: String) throws {
    #expect(try read(text) == nil)
  }

  @Test("should read the owner's own names and order beside the English ones")
  func shouldFollowLocale() throws {
    #expect(try read("9 märz", locale: "de_DE") == "2026-03-09")
    #expect(try read("9. marz", locale: "de_DE") == "2026-03-09")
    #expect(try read("freitag", locale: "de_DE") == "2026-03-13")
    #expect(try read("next friday", locale: "de_DE") == "2026-03-20")
    #expect(try read("3/9", locale: "en_GB") == "2026-09-03")
  }
}
