import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("DateText", TestTimeLimit.quick)
struct DateTextTests {
  private let locale = Locale(identifier: "en_US")

  private func day(_ text: String) throws -> CivilDate { try #require(CivilDate(text)) }

  @Test("should name the days around today")
  func shouldNameTheDaysAroundToday() throws {
    let today = try day("2026-03-09")
    #expect(DateText.day(today, today: today, locale: locale) == "Today")
    #expect(DateText.day(today.adding(days: 1), today: today, locale: locale) == "Tomorrow")
    #expect(DateText.day(today.adding(days: -1), today: today, locale: locale) == "Yesterday")
    #expect(DateText.day(try day("2026-03-20"), today: today, locale: locale) == "Mar 20")
    #expect(DateText.day(try day("2027-03-20"), today: today, locale: locale) == "Mar 20, 2027")
  }

  @Test("should keep the day and the hour wherever the device is")
  func shouldKeepTheHour() throws {
    let value = DateValue(try day("2026-03-09"), minute: 9 * 60 + 30)
    let text = DateText.string(value, locale: locale)
    #expect(text.hasPrefix("Mar 9, 2026, 9:30"))
    #expect(text.hasSuffix("AM"))
  }

  @Test("should show the end of a range once")
  func shouldShowRanges() throws {
    let start = try day("2026-03-09")
    #expect(DateText.string(DateValue(start, end: start.adding(days: 2)), locale: locale) == "Mar 9, 2026 – Mar 11, 2026")
    let hours = DateText.string(DateValue(start, minute: 540, end: start, endMinute: 600), locale: locale)
    #expect(hours.components(separatedBy: "Mar 9").count == 2)
  }
}
