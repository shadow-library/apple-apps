import CoreGraphics
import FolioCore
import Testing

@testable import Folio

@Suite("The calendar", TestTimeLimit.quick)
struct CalendarGeometryTests {
  private static let geometry = CalendarGeometry(width: 700, weekHeight: 128, head: 24, lane: 20, weekCount: 5)
  private static let today = LayoutBench.today

  @Test("should show as many lanes as fit, and leave a line to say how many do not")
  func shouldFitLanes() {
    #expect(Self.geometry.shownLanes(of: 5) == 5 && Self.geometry.shownLanes(of: 6) == 4 && Self.geometry.shownLanes(of: 0) == 0)
    let flat = CalendarGeometry(width: 700, weekHeight: 30, head: 24, lane: 20, weekCount: 5)
    #expect(flat.shownLanes(of: 3) == 0)
    let height = CalendarGeometry.height(lanes: 7, head: 24, lane: 20)
    #expect(CalendarGeometry(width: 700, weekHeight: height, head: 24, lane: 20, weekCount: 1).shownLanes(of: 7) == 7)
  }

  @Test("should find the day under a point and nothing beside the days")
  func shouldHitDays() {
    #expect(Self.geometry.index(at: CGPoint(x: 0, y: 0)) == 0 && Self.geometry.index(at: CGPoint(x: 699, y: 639)) == 34 && Self.geometry.index(at: CGPoint(x: 250, y: 130)) == 9)
    #expect(
      Self.geometry.index(at: CGPoint(x: -1, y: 10)) == nil && Self.geometry.index(at: CGPoint(x: 700, y: 10)) == nil && Self.geometry.index(at: CGPoint(x: 10, y: 640)) == nil)
    #expect(Self.geometry.frame(columns: 2...4, lane: 1) == CGRect(x: 200, y: 44, width: 300, height: 20))
  }

  @Test("should keep the day a row was taken by under the pointer, and move the rest along")
  func shouldMoveRows() {
    let rows = (0..<3).map { _ in PageID.new() }
    let dates = [rows[0]: DatedRow(rows[0], Self.today, to: Self.today.adding(days: 4)), rows[1]: DatedRow(rows[1], Self.today.adding(days: 10))]
    let target = Self.today.adding(days: 7)
    #expect(
      CalendarMove.moves(rows, dates: dates, from: Self.today.adding(days: 2), to: target) == [
        RowMove(row: rows[0], day: Self.today.adding(days: 5)), RowMove(row: rows[1], day: Self.today.adding(days: 15)), RowMove(row: rows[2], day: target),
      ])
    #expect(CalendarMove.moves([rows[0]], dates: dates, from: nil, to: target) == [RowMove(row: rows[0], day: target)])
    #expect(CalendarMove.moves([rows[0]], dates: dates, from: Self.today.adding(days: 9), to: target) == [RowMove(row: rows[0], day: target)])
    #expect(CalendarMove.moves([rows[0]], dates: dates, from: target, to: target) == [RowMove(row: rows[0], day: target)])
    #expect(CalendarMove.moves([rows[0]], dates: dates, from: Self.today, to: Self.today).isEmpty)
  }

  @Test("should turn from month to month and from week to week")
  func shouldTurnPages() throws {
    let last = try #require(CivilDate(year: 2026, month: 1, day: 31))
    #expect(CalendarMode.month.day(1, from: last) == CivilDate(year: 2026, month: 2, day: 1) && CalendarMode.month.day(-1, from: last) == CivilDate(year: 2025, month: 12, day: 1))
    #expect(CalendarMode.week.day(-1, from: last) == CivilDate(year: 2026, month: 1, day: 24))
  }

  @Test("should list the rows of a day and color them by their group")
  @MainActor
  func shouldCollectRows() async throws {
    let bench = try await LayoutBench(.calendar)
    let long = try await bench.add("Trip", -1, to: 2, option: 1)
    let short = try await bench.add("Call", 0)
    let undated = try await bench.add("Someday")
    let snapshot = try await bench.snapshot { $0.grouping = GroupingRule(.property(bench.priority)) }
    let data = CalendarData(snapshot, mode: .month, around: Self.today, firstWeekday: 1)
    #expect(data.rows(on: Self.today).map(\.id) == [long, short] && data.rows(on: Self.today.adding(days: 2)).map(\.id) == [long] && data.layout.undated == [undated])
    #expect(data.colors[long] == snapshot.color(of: .option(bench.priorities[1])) && data.colors[long] != nil && data.colors[short] == nil)
    #expect(CalendarData(snapshot, mode: .week, around: Self.today, firstWeekday: 7).layout.weeks.map(\.days[0]) == [Self.today.adding(days: -1)])
  }

  @Test("should step rows in time without making one shorter than a day")
  func shouldNudgeDates() {
    let day = DatedRow(.new(), Self.today)
    #expect(
      DateNudge.weekLater.days(of: day) == Self.today.adding(days: 7)...Self.today.adding(days: 7) && DateNudge.endLater.days(of: day) == Self.today...Self.today.adding(days: 1))
    #expect(!DateNudge.startLater.changes(day) && !DateNudge.endEarlier.changes(day) && DateNudge.startEarlier.changes(day) && DateNudge.removeDate.changes(day))
  }
}
