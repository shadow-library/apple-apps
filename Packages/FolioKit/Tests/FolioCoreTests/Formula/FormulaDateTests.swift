import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Formula dates", TestTimeLimit.quick)
struct FormulaDateTests {
  private let sample = FormulaSample.shared

  private func check(_ formula: String, _ expected: String) { #expect(sample.words(formula) == expected, "\(formula)") }

  /// `D("…")` is short for `parseDate("…")`.
  private func check(short formula: String, _ expected: String) { check(formula.replacing("D(\"", with: "parseDate(\""), expected) }

  @Test(arguments: [
    ("today()", "2026-03-09"), ("now()", "2026-03-09 09:30"), ("dateAdd(D(\"2024-01-31\"), 1, \"months\")", "2024-02-29"),
    ("dateAdd(D(\"2024-02-29\"), 1, \"years\")", "2025-02-28"),
    ("dateAdd(D(\"2024-02-29\"), 4, \"year\")", "2028-02-29"), ("dateAdd(D(\"2026-11-30\"), 1, \"quarter\")", "2027-02-28"),
    ("dateAdd(D(\"2026-12-31\"), 1, \"Days\")", "2027-01-01"),
    ("dateAdd(D(\"2024-02-28\"), 1, \" day \")", "2024-02-29"), ("dateAdd(D(\"2026-03-09\"), 2, \"weeks\")", "2026-03-23"),
    ("dateAdd(D(\"2026-03-09\"), 2, \"hours\")", "2026-03-09 02:00"),
    ("dateAdd(D(\"2026-03-09 23:30\"), 45, \"minutes\")", "2026-03-10 00:15"), ("dateSubtract(D(\"2026-03-01 00:10\"), 20, \"minutes\")", "2026-02-28 23:50"),
    ("dateSubtract(D(\"2026-03-31\"), 1, \"months\")", "2026-02-28"), ("dateAdd(today(), -1, \"months\")", "2026-02-09"),
    ("dateAdd(prop(\"Trip\"), 1, \"days\")", "2026-03-10 10:00 \u{2192} 2026-03-12 18:30"),
    ("dateAdd(today(), 1.5, \"days\")", "!expects_whole_number"), ("dateAdd(today(), 1, \"fortnights\")", "!unknown_unit"), ("dateAdd(today(), 1, empty)", "!unknown_unit"),
    ("dateAdd(empty, 1, \"days\")", ""), ("dateAdd(today(), empty, \"days\")", ""), ("dateAdd(\"2026-03-09\", 1, \"days\")", "!expects_date"),
    ("dateAdd(D(\"9999-12-31\"), 1, \"days\")", "!date_out_of_range"),
    ("dateAdd(D(\"9999-12-01\"), 1, \"months\")", "!date_out_of_range"), ("dateSubtract(D(\"0001-01-01\"), 1, \"minutes\")", "!date_out_of_range"),
    ("dateSubtract(D(\"0001-01-31\"), 1, \"months\")", "!date_out_of_range"),
    ("dateAdd(today(), 99999999999999, \"years\")", "!date_out_of_range"), ("dateAdd(D(\"9999-11-30\"), 1, \"months\")", "9999-12-30"),
    ("dateAdd(D(\"0001-02-28\"), -1, \"months\")", "0001-01-28"),
  ])
  func shouldMoveDates(_ formula: String, _ expected: String) { check(short: formula, expected) }

  @Test(arguments: [
    ("dateBetween(D(\"2026-03-12\"), today(), \"days\")", "3"), ("dateBetween(today(), D(\"2026-03-12\"), \"days\")", "-3"),
    ("dateBetween(D(\"2026-03-12 08:00\"), today(), \"days\")", "3"),
    ("dateBetween(D(\"2026-03-10 09:00\"), now(), \"days\")", "0"), ("dateBetween(D(\"2026-03-10 09:30\"), now(), \"days\")", "1"),
    ("dateBetween(D(\"2026-02-28\"), D(\"2026-01-31\"), \"months\")", "1"),
    ("dateBetween(D(\"2026-02-27\"), D(\"2026-01-31\"), \"months\")", "0"), ("dateBetween(D(\"2026-01-31\"), D(\"2026-02-28\"), \"months\")", "-1"),
    ("dateBetween(D(\"2025-02-28\"), D(\"2024-02-29\"), \"years\")", "1"),
    ("dateBetween(D(\"2025-02-27\"), D(\"2024-02-29\"), \"years\")", "0"), ("dateBetween(D(\"2026-03-09\"), D(\"2025-03-10\"), \"years\")", "0"),
    ("dateBetween(D(\"2026-10-01\"), D(\"2026-01-02\"), \"quarters\")", "2"),
    ("dateBetween(D(\"2026-03-22\"), D(\"2026-03-09\"), \"weeks\")", "1"), ("dateBetween(now(), today(), \"minutes\")", "570"), ("dateBetween(today(), now(), \"hours\")", "-9"),
    ("dateBetween(prop(\"Trip\"), today(), \"hours\")", "10"), ("dateBetween(D(\"2026-02-09 09:00\"), D(\"2026-01-09 09:30\"), \"months\")", "0"),
    ("dateBetween(empty, today(), \"days\")", ""),
    ("dateBetween(D(\"9999-12-31\"), D(\"0001-01-01\"), \"days\")", "3652058"), ("dateBetween(today(), today(), \"eons\")", "!unknown_unit"),
    ("dateBetween(1, today(), \"days\")", "!expects_date"),
  ])
  func shouldCountWhatLiesBetween(_ formula: String, _ expected: String) { check(short: formula, expected) }

  @Test(arguments: [
    ("dateStart(prop(\"Trip\"))", "2026-03-09 10:00"), ("dateEnd(prop(\"Trip\"))", "2026-03-11 18:30"), ("dateEnd(today())", "2026-03-09"), ("dateEnd(empty)", ""),
    ("dateRange(today(), prop(\"Due date\"))", "2026-03-09 \u{2192} 2026-03-12"), ("dateRange(today(), today())", "2026-03-09"),
    ("dateRange(prop(\"Due date\"), today())", "!range_reversed"),
    ("dateRange(now(), today())", "2026-03-09 09:30"), ("dateRange(today(), now())", "2026-03-09 \u{2192} 2026-03-09 09:30"),
    ("dateRange(D(\"2026-03-09 10:00\"), now())", "!range_reversed"),
    ("dateRange(today(), empty)", ""), ("dateRange(today(), prop(\"Trip\"))", "2026-03-09 \u{2192} 2026-03-11 18:30"), ("year(today())", "2026"), ("month(today())", "3"),
    ("day(today())", "9"),
    ("weekday(D(\"2026-03-15\"))", "7"), ("week(D(\"2027-01-01\"))", "53"), ("week(D(\"2024-12-30\"))", "1"), ("week(D(\"2026-01-01\"))", "1"), ("week(D(\"0001-01-01\"))", "1"),
    ("hour(now())", "9"),
    ("minute(now())", "30"), ("hour(today())", ""), ("minute(empty)", ""), ("year(\"2026\")", "!expects_date"),
  ])
  func shouldTakeDatesApart(_ formula: String, _ expected: String) { check(short: formula, expected) }

  @Test(arguments: [
    ("YYYY-MM-DD", "2026-03-09"), ("D.M.YY", "9.3.26"), ("dddd, MMMM D, YYYY", "Monday, March 9, 2026"), ("ddd MMM DD", "Mon Mar 09"), ("HH:mm", "15:05"), ("H:m", "15:5"),
    ("h:mm A", "3:05 PM"),
    ("hh:mm a", "03:05 pm"), ("[Q]Q YYYY", "Q1 2026"), ("[W]WW/W", "W11/11"), ("[week] W", "week 11"), ("[open", "[open"), ("", ""), ("MMMMM", "March3"), ("\u{E9} D", "\u{E9} 9"),
  ])
  func shouldFormatDates(_ pattern: String, _ expected: String) throws {
    #expect(try FormulaDates.text(FormulaSample.date("2026-03-09T15:05"), pattern: pattern, names: FormulaDateNames()) == expected)
  }

  @Test func shouldFormatWithNamesOfAnotherLanguage() {
    let months = "\"Januar,Februar,M\u{E4}rz,April,Mai,Juni,Juli,August,September,Oktober,November,Dezember\".split(\",\")"
    let days = "\"Montag,Dienstag,Mittwoch,Donnerstag,Freitag,Samstag,Sonntag\".split(\",\")"
    check("formatDate(today(), \"dddd, D. MMMM\", \(months), \(days))", "Montag, 9. M\u{E4}rz")
    check("formatDate(today(), \"ddd MMM\", \(months), [])", "Mon M\u{E4}r")
    check("formatDate(today(), \"MMM\", [\"Jan\"])", "!argument_out_of_range")
    check("formatDate(empty, \"MMM\")", "")
    check("formatDate(d, \"MMM\")", "!unknown_name")
    check("formatDate(prop(\"Trip\"), \"MMM D, HH:mm\")", "Mar 9, 10:00 \u{2192} Mar 11, 18:30")
    check("formatDate(parseDate(\"2026-03-09 00:07\"), \"h:mm a\")", "12:07 am")
    check("formatDate(parseDate(\"2026-03-09 12:00\"), \"h A\")", "12 PM")
  }

  @Test(arguments: [
    ("2026-03-09", "2026-03-09"), ("2026-3-9", "2026-03-09"), ("2026/03/09", "2026-03-09"), ("2026.3.9 9:05", "2026-03-09 09:05"), (" 2026-03-09T09:05:59 ", "2026-03-09 09:05"),
    ("2026-03-09/2026-03-11", "2026-03-09 \u{2192} 2026-03-11"), ("2026-03-09 10:00 \u{2192} 2026-03-11 18:30", "2026-03-09 10:00 \u{2192} 2026-03-11 18:30"),
    ("2024-02-29", "2024-02-29"), (" ", ""),
    ("2026-02-29", "!not_a_date"), ("03/09/2026", "!not_a_date"), ("26-03-09", "!not_a_date"), ("2026-03", "!not_a_date"), ("2026-03-09 24:00", "!not_a_date"),
    ("2026-03-09 9", "!not_a_date"),
    ("2026-03/09", "!not_a_date"), ("tomorrow", "!not_a_date"), ("2026-03-09 \u{2192}", "!not_a_date"), ("\u{0662}\u{0660}\u{0662}\u{0666}-03-09", "!not_a_date"),
    ("2026-03-09 -1:30", "!not_a_date"),
  ])
  func shouldReadDatesWrittenYearFirst(_ text: String, _ expected: String) { check("parseDate(\"\(text)\")", expected) }

  @Test func shouldReadBackEveryDateItWrites() throws {
    try forAll { generator in
      let start = CivilDate(dayNumber: generator.int(in: -700_000...2_900_000))
      let minute = generator.chance(0.5) ? generator.int(in: 0...1439) : nil
      let end = generator.chance(0.5) ? start.adding(days: generator.int(in: 1...400)) : nil
      let date = DateValue(start, minute: minute, end: end, endMinute: generator.chance(0.5) ? generator.int(in: 0...1439) : nil)
      #expect(FormulaDates.date(in: FormulaDates.text(date)) == date)
    }
  }

  @Test func shouldCountAndAddToTheSameDay() throws {
    try forAll { generator in
      func point() -> DateValue { DateValue(CivilDate(dayNumber: generator.int(in: 0...30_000)), minute: generator.int(in: 0...1439)) }
      let (first, second) = (point(), point())
      let (earlier, later) = first < second ? (first, second) : (second, first)
      for unit in FormulaUnit.allCases {
        let count = FormulaDates.count(from: earlier, to: later, in: unit)
        #expect(count >= 0 && FormulaDates.count(from: later, to: earlier, in: unit) == -count)
        let (reached, passed) = (try FormulaDates.adding(count, unit, to: earlier), try FormulaDates.adding(count + 1, unit, to: earlier))
        #expect(reached <= later && passed > later, "\(earlier.text) \(later.text) \(unit)")
      }
    }
  }
}
