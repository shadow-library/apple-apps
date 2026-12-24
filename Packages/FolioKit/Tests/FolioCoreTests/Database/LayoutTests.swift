import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Database layouts", TestTimeLimit.quick)
struct LayoutTests {
  private static let today = DatabaseDay.today

  private static func random(_ seed: Int, count: Int = 60) -> [DatedRow] {
    var random = DatabaseRandom(seed: UInt64(seed))
    return (0..<count).map { _ in
      let first = today.adding(days: Int.random(in: -40...40, using: &random))
      return DatedRow(.new(), first, to: first.adding(days: max(0, Int.random(in: -6...12, using: &random))), startMinute: Bool.random(using: &random) ? 60 : nil)
    }
  }

  @Test func shouldLayOutAMonthInWholeWeeks() throws {
    let month = CalendarLayout.month(of: Self.today, firstWeekday: 1, DatedRows(dated: []))
    #expect(month.weeks.count == 6 && month.weeks[0].days[0].description == "2026-02-23" && month.weeks[5].days[6].description == "2026-04-05")
    #expect([month.period.lowerBound, month.period.upperBound].map(\.description) == ["2026-03-01", "2026-03-31"])
    #expect(CalendarLayout.month(of: Self.today, firstWeekday: 7, DatedRows(dated: [])).weeks.count == 5)
    let february = try #require(CivilDate(year: 2027, month: 2, day: 28))
    #expect(CalendarLayout.month(of: february, firstWeekday: 1, DatedRows(dated: [])).weeks.count == 4)
    #expect(CalendarLayout.week(of: Self.today.adding(days: 6), firstWeekday: 1, DatedRows(dated: [])).weeks[0].days[0] == Self.today)
  }

  @Test func shouldSplitARowThatLastsIntoWeeks() {
    let (long, short, before) = (PageID.new(), PageID.new(), PageID.new())
    let rows = DatedRows(
      dated: [DatedRow(short, Self.today), DatedRow(long, Self.today.adding(days: -2), to: Self.today.adding(days: 8)), DatedRow(before, Self.today.adding(days: -60))],
      undated: [.new()])
    let month = CalendarLayout.month(of: Self.today, firstWeekday: 1, rows)
    let bars = month.weeks.map { $0.bars.filter { $0.row == long } }
    #expect(bars.map(\.count) == [0, 1, 1, 1, 0, 0])
    #expect(bars[1][0].columns == 5...6 && !bars[1][0].startsEarlier && bars[1][0].endsLater)
    #expect(bars[2][0].columns == 0...6 && bars[2][0].startsEarlier && bars[2][0].lane == 0)
    #expect(bars[3][0].columns == 0...1 && !bars[3][0].endsLater)
    #expect(month.weeks[2].rows(on: 0) == [long, short] && month.weeks[2].laneCount == 2 && month.weeks[2].hiddenCounts(showing: 1) == [1, 0, 0, 0, 0, 0, 0])
    #expect(month.undated.count == 1 && !month.weeks.contains { $0.bars.contains { $0.row == before } })
  }

  @Test(arguments: 0..<30)
  func shouldNeverLetTwoRowsShareALaneOnOneDay(seed: Int) {
    let rows = Self.random(seed)
    let month = CalendarLayout.month(of: Self.today, firstWeekday: seed % 7 + 1, DatedRows(dated: rows))
    for week in month.weeks {
      for column in 0..<7 {
        let lanes = week.bars.filter { $0.columns.contains(column) }.map(\.lane)
        #expect(Set(lanes).count == lanes.count)
        #expect(lanes.count == rows.count { $0.first <= week.days[column] && $0.last >= week.days[column] })
      }
      #expect(week.laneCount == (week.bars.map(\.lane).max() ?? -1) + 1)
      #expect(week.laneCount == (0..<7).map { column in week.bars.count { $0.columns.contains(column) } }.max(), "no more lanes than the busiest day needs")
    }
    let timeline = TimelineLayout(DatedRows(dated: rows), scale: .month, around: Self.today, firstWeekday: 1, lanes: .shared)
    for (index, bar) in timeline.bars.enumerated() {
      #expect(bar.offset >= 0 && bar.dayCount >= 1 && bar.offset + bar.dayCount <= timeline.dayCount && bar.lane < timeline.laneCount)
      for other in timeline.bars.dropFirst(index + 1) where other.lane == bar.lane {
        #expect(bar.offset + bar.dayCount <= other.offset || other.offset + other.dayCount <= bar.offset)
      }
    }
    #expect(timeline.bars.count + timeline.earlier.count + timeline.later.count == rows.count)
  }

  @Test func shouldPlaceBarsOnATimeline() {
    let rows = [
      DatedRow(.new(), Self.today, to: Self.today.adding(days: 2)), DatedRow(.new(), Self.today.adding(days: -100), to: Self.today), DatedRow(.new(), Self.today.adding(days: 100)),
    ]
    let timeline = TimelineLayout(DatedRows(dated: rows), scale: .week, around: Self.today, firstWeekday: 1)
    #expect(timeline.dayCount == 21 && timeline.range.lowerBound == Self.today.adding(days: -7) && timeline.offset(of: Self.today) == 7)
    #expect(timeline.bars.map(\.offset) == [7, 0] && timeline.bars.map(\.dayCount) == [3, 8] && timeline.bars.map(\.lane) == [0, 1] && timeline.laneCount == 3)
    #expect(timeline.bars.map(\.startsEarlier) == [false, true] && timeline.later == [rows[2]] && timeline.earlier.isEmpty)
    #expect(timeline.ticks.count == 21 && timeline.ticks.filter(\.isMajor).map(\.offset) == [0, 7, 14])
    #expect(timeline.offset(of: Self.today.adding(days: 50)) == nil)
  }

  @Test func shouldShowTheScaleAroundADay() {
    let expected: [(TimelineScale, String, String, Int)] = [
      (.week, "2026-03-02", "2026-03-22", 21), (.month, "2026-02-01", "2026-04-30", 16), (.quarter, "2025-10-01", "2026-06-30", 46), (.year, "2025-01-01", "2027-12-31", 36),
    ]
    for (scale, first, last, ticks) in expected {
      let timeline = TimelineLayout(DatedRows(dated: []), scale: scale, around: Self.today, firstWeekday: 1)
      #expect([timeline.range.lowerBound.description, timeline.range.upperBound.description] == [first, last], "\(scale)")
      #expect(timeline.ticks.count == ticks, "\(scale)")
      #expect(timeline.ticks.contains(where: \.isMajor) && timeline.ticks.allSatisfy { timeline.offset(of: $0.day) == $0.offset })
    }
  }

  @Test func shouldTakeDatesFromTheFieldsOfAView() async throws {
    let tasks = try await TaskDatabase.make()
    let end = try await tasks.desk.databases.addProperty(PropertyDraft("End", .date), to: tasks.id)
    let today = Self.today
    let rows = [
      try await tasks.add("Range", [tasks.due: .date(DateValue(today, minute: 60, end: today.adding(days: 2)))]),
      try await tasks.add("Ends", [tasks.due: .day(today), end: .day(today.adding(days: 5))]),
      try await tasks.add("Backwards", [tasks.due: .day(today), end: .day(today.adding(days: -5))]),
      try await tasks.add("None", [end: .day(today)]),
    ]
    let snapshot = try await tasks.desk.snapshot(tasks.id) { view in
      view.layout = .known(.timeline)
      view.options.endField = .property(end)
    }
    #expect(snapshot.dateField == .property(tasks.due) && snapshot.endField == .property(end))
    let dated = snapshot.datedRows()
    #expect(dated.undated == [rows[3]] && dated.dated.map(\.dayCount) == [3, 6, 1] && dated.dated[0].startMinute == 60)
    let created = try await tasks.desk.snapshot(tasks.id) { view in
      view.layout = .known(.calendar)
      view.options.dateField = .created
    }
    #expect(created.datedRows().dated.count == 4)
    let gone = try await tasks.desk.snapshot(tasks.id) { view in
      view.layout = .known(.calendar)
      view.columns = [ViewColumn(.title), ViewColumn(.property(tasks.due), visible: false)]
      view.options.dateField = .property(.new())
    }
    #expect(gone.datedRows().dated.count == 3, "a date property that is gone gives way to the first one, whose values are read then")
    let reordered = try await tasks.desk.snapshot(tasks.id) { view in
      view.layout = .known(.calendar)
      view.columns = [ViewColumn(.title), ViewColumn(.property(end), visible: false), ViewColumn(.property(tasks.due), visible: false)]
    }
    #expect(reordered.dateField == .property(tasks.due) && reordered.datedRows().dated.count == 3, "whatever order the view lists them in")
  }

  @Test func shouldSayWhatACardShows() async throws {
    let tasks = try await TaskDatabase.make()
    try await tasks.add("One", [tasks.points: .number(1)])
    let view = try await tasks.desk.databases.addView("", .gallery, to: tasks.id)
    let snapshot = try await tasks.desk.snapshot(tasks.id, view)
    #expect(snapshot.cardFields(of: snapshot.rows[0]).map(\.key) == [.property(tasks.points)] && snapshot.picture(of: snapshot.rows[0]) == nil)
  }
}

@Suite("Value text", TestTimeLimit.quick)
struct ValueTextTests {
  private static let options: [OptionID] = [.new(), .new()]
  private static let page = PageID.new()
  private static let names = ValueNames(options: [options[0]: ("Red", 0), options[1]: ("Blue", 1)], pages: [page: ""], tags: [:])
  private static let english = Locale(identifier: "en_US")

  private static func text(_ form: ValueText.Form = .display, _ locale: String = "en_US") -> ValueText {
    ValueText(names: names, form: form, locale: Locale(identifier: locale), untitled: "Untitled")
  }

  private static func spaced(_ text: String) -> String { text.replacing("\u{202F}", with: " ").replacing("\u{00A0}", with: " ") }

  @Test func shouldWriteNumbersInTheirFormat() {
    let number = Decimal(string: "1234.5") ?? 0
    let samples: [(NumberFormat, String, String, String)] = [
      (.plain, "en_US", "1234.5", "1234.5"), (.plain, "de_DE", "1234,5", "1234.5"), (NumberFormat(.grouped, decimals: 2), "en_US", "1,234.50", "1234.5"),
      (NumberFormat(.grouped), "de_DE", "1.234,5", "1234.5"), (NumberFormat(.percent), "en_US", "123,450%", "123450%"),
      (NumberFormat(.percent, decimals: 1), "de_DE", "123.450,0 %", "123450%"),
      (NumberFormat(.currency, currency: "USD"), "en_US", "$1,234.50", "1234.5"), (NumberFormat(.currency, decimals: 0, currency: "EUR"), "de_DE", "1.235 €", "1234.5"),
      (NumberFormat(.currency), "en_US", "1,234.50", "1234.5"), (NumberFormat(.plain, decimals: 0), "en_US", "1235", "1234.5"),
    ]
    for (format, locale, shown, data) in samples {
      #expect(Self.spaced(Self.text(.display, locale).string(for: number, as: format)) == shown, "\(format) \(locale)")
      #expect(Self.text(.data, locale).string(for: number, as: format) == data)
    }
    #expect(Self.text().string(for: .number(Decimal(string: "0.6667") ?? 0), as: NumberFormat(.percent)) == "66.67%")
    #expect(Self.text().string(for: Decimal(string: "0.1") ?? 0, as: .plain) == "0.1")
  }

  @Test func shouldWriteEveryKindOfValue() {
    let day = DatabaseDay.today
    let text = Self.text()
    let samples: [(ComputedValue, String, String)] = [
      (.empty, "", ""), (.loop, "", ""), (.text("a"), "a", "a"), (.flag(true), "Yes", "Yes"), (.options(Self.options + [.new()]), "Red, Blue", "Red, Blue"),
      (.pages([Self.page, .new()]), "Untitled", "Untitled"), (.tags([.new()]), "", ""), (.list([.number(1), .empty, .text("b")]), "1, b", "1, b"),
      (.date(DateValue(day)), "Mar 9, 2026", "2026-03-09"), (.date(DateValue(day, minute: 545)), "Mar 9, 2026 at 9:05 AM", "2026-03-09T09:05"),
      (.date(DateValue(day, end: day.adding(days: 1))), "Mar 9, 2026 – Mar 10, 2026", "2026-03-09/2026-03-10"),
      (.date(DateValue(day, minute: 545, end: day, endMinute: 600)), "Mar 9, 2026 at 9:05 AM – 10:00 AM", "2026-03-09T09:05/2026-03-09T10:00"),
    ]
    for (value, shown, data) in samples {
      #expect(Self.spaced(text.string(for: value)).replacing(", 9:05", with: " at 9:05") == shown)
      #expect(Self.text(.data).string(for: value) == data)
    }
  }

  @Test func shouldNameGroups() {
    let text = Self.text()
    let day = DatabaseDay.today
    let samples: [(RowGroup.Key, String?)] = [
      (.none, nil), (.status(.done), nil), (.option(Self.options[0]), "Red"), (.flag(false), "No"), (.date(day, .day), "Mar 9, 2026"),
      (.date(day.startOfMonth, .month), "March 2026"),
      (.date(day.startOfYear, .year), "2026"), (.date(day, .week), "Mar 9, 2026 – Mar 15, 2026"), (.number(5), "5"), (.text("x"), "x"),
    ]
    for (key, expected) in samples { #expect(text.string(for: key) == expected) }
    #expect(Self.text(.data).string(for: .date(day.startOfMonth, .month)) == "2026-03")
  }
}
