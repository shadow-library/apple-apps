import CoreGraphics
import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("The timeline", TestTimeLimit.quick)
struct TimelineTests {
  private static let today = LayoutBench.today

  private static func geometry(_ scale: TimelineScale, viewport: CGFloat = 800, title: CGFloat = 200) -> TimelineGeometry {
    TimelineGeometry(TimelineLayout.range(of: scale, around: today, firstWeekday: 1), scale, viewport: viewport, title: title)
  }

  @Test("should never show more than one of the three periods it covers", arguments: TimelineScale.allCases)
  func shouldFillTheTrack(scale: TimelineScale) {
    for viewport: CGFloat in [320, 800, 2400] {
      let geometry = Self.geometry(scale, viewport: viewport)
      #expect(geometry.day >= TimelineGeometry.least(scale) && geometry.track <= CGFloat(geometry.dayCount) * geometry.day / 3 + 0.01)
      let middle = geometry.middle(offset: 0)
      #expect(CivilDate(dayNumber: Int(middle)) < Self.today || scale == .week && middle < Double(Self.today.dayNumber))
    }
  }

  @Test("should turn days into distances and back")
  func shouldConvert() {
    let geometry = Self.geometry(.month)
    for offset in [0, 1, 17, geometry.dayCount - 1] {
      let day = CivilDate(dayNumber: geometry.first + offset)
      #expect(geometry.date(at: geometry.x(Double(day.dayNumber)) + 0.1) == day && geometry.date(at: geometry.x(Double(day.dayNumber) + 1) - 0.1) == day)
    }
    #expect(geometry.date(at: 199) == nil && geometry.date(at: geometry.width) == nil)
    let middle = Double(Self.today.dayNumber) + 0.25
    #expect(abs(geometry.middle(offset: geometry.offset(middle: middle)) - middle) < 0.001)
    #expect(geometry.offset(middle: 0) == 0 && geometry.offset(middle: 1_000_000) == geometry.width - 800)
  }

  @Test("should cut bars off at the ends of the days it covers")
  func shouldSpanDays() throws {
    let geometry = Self.geometry(.week)
    let first = CivilDate(dayNumber: geometry.first)
    let cut = try #require(geometry.span(first.adding(days: -3)...first.adding(days: 1)))
    #expect(cut.x == 200 && cut.width == 2 * geometry.day)
    let whole = try #require(geometry.span(first.adding(days: 2)...first.adding(days: 2)))
    #expect(whole.x == 200 + 2 * geometry.day && whole.width == geometry.day)
    #expect(geometry.span(first.adding(days: -9)...first.adding(days: -1)) == nil && geometry.span(first.adding(days: 21)...first.adding(days: 30)) == nil)
  }

  @Test("should tell which days show in steps that are worth a change")
  func shouldTellVisibleDays() {
    let week = Self.geometry(.week)
    let shown = week.visible(offset: 7 * week.day)
    #expect(shown == week.first + 7...week.first + 13)
    let year = Self.geometry(.year)
    let changes = Set((0..<100).map { year.visible(offset: CGFloat($0) / 10) })
    #expect(changes.count <= 4)
  }

  @Test("should bring a short bar to the middle and a long one in from its start")
  func shouldCenterBars() {
    let geometry = Self.geometry(.month)
    #expect(geometry.middle(of: Self.today...Self.today) == Double(Self.today.dayNumber) + 0.5)
    let long = geometry.middle(of: Self.today...Self.today.adding(days: 900))
    let start = geometry.x(Double(Self.today.dayNumber)) - (geometry.x(long) - geometry.track / 2)
    #expect(start > 0 && start < geometry.track * 0.1)
  }

  @Test("should head the days with whole months or years")
  func shouldHeadPeriods() throws {
    let range = try #require(CivilDate(year: 2025, month: 12, day: 29))...(try #require(CivilDate(year: 2026, month: 2, day: 3)))
    let months = TimelinePeriod.heads(of: range, .month)
    #expect(months.map(\.lowerBound.month) == [12, 1, 2] && months.first?.lowerBound == range.lowerBound && months.last?.upperBound == range.upperBound)
    #expect(TimelinePeriod.heads(of: range, .year).map(\.lowerBound.year) == [2025, 2026])
    let end = CivilDate(dayNumber: .max / 2)
    #expect(TimelinePeriod.heads(of: end.adding(days: -40)...end, .month).last?.upperBound == end)
  }

  @Test("should find the days off of the owner's calendar")
  func shouldFindWeekends() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    let weekends = TimelinePeriod.weekends(in: Self.today...Self.today.adding(days: 13), calendar)
    #expect(weekends == [Self.today.adding(days: 5)...Self.today.adding(days: 6), Self.today.adding(days: 12)...Self.today.adding(days: 13)])
  }

  @Test("should step a whole period")
  func shouldStepPeriods() throws {
    let day = try #require(CivilDate(year: 2026, month: 1, day: 31))
    #expect(TimelinePeriod.step(.week, -1, from: day) == day.adding(days: -7) && TimelinePeriod.step(.month, 1, from: day) == CivilDate(year: 2026, month: 2, day: 28))
    #expect(
      TimelinePeriod.step(.quarter, 1, from: day) == CivilDate(year: 2026, month: 4, day: 30)
        && TimelinePeriod.step(.year, -1, from: day) == CivilDate(year: 2025, month: 1, day: 31))
  }

  @Test("should keep a label within the stretch it names")
  func shouldSlideLabels() {
    #expect(TimelineLabel.shift(hidden: 0, label: 50, stretch: 200) == 0 && TimelineLabel.shift(hidden: 80, label: 50, stretch: 200) == 80)
    #expect(TimelineLabel.shift(hidden: 500, label: 50, stretch: 200) == 150 && TimelineLabel.shift(hidden: 500, label: 50, stretch: 20) == 0)
  }

  @Test("should move bars by whole days and never pull one to nothing")
  func shouldPull() {
    let (row, other) = (DatedRow(.new(), Self.today, to: Self.today.adding(days: 3)), DatedRow(.new(), Self.today.adding(days: 8)))
    var whole = TimelinePull(.whole, row, with: [other, row], at: 100.2)
    whole.move(to: 100.6)
    #expect(whole.changes.isEmpty)
    whole.move(to: 102.4)
    #expect(
      whole.days == Self.today.adding(days: 2)...Self.today.adding(days: 5) && whole.days(of: other.id)?.lowerBound == Self.today.adding(days: 10) && whole.changes.count == 2)
    var start = TimelinePull(.start, row, with: [other], at: 0)
    start.move(to: 9)
    #expect(start.days == row.last...row.last && start.days(of: other.id) == nil)
    var end = TimelinePull(.end, row, at: 0)
    end.move(to: -9)
    #expect(end.days == row.first...row.first && end.changes.map(\.row) == [row.id])
    end.move(to: 2)
    #expect(end.days == row.first...Self.today.adding(days: 5))
  }

  @Test("should give each row a line, or share lines between rows that do not meet")
  @MainActor
  func shouldPlaceLines() async throws {
    let bench = try await LayoutBench(.timeline)
    let one = try await bench.add("One", 0, to: 2)
    let two = try await bench.add("Two", 1)
    let three = try await bench.add("Three", 4)
    let far = try await bench.add("Far", 400)
    let undated = try await bench.add("Someday")
    let snapshot = try await bench.snapshot()
    func data(_ shares: Bool) -> TimelineData { TimelineData(snapshot, scale: .month, around: Self.today, firstWeekday: 1, sharesLanes: shares, folded: []) }

    let separate = data(false)
    #expect(separate.places.map(\.row) == [one, two, three, far, undated] && separate.lines.count == 6)
    #expect(separate.lines.map(\.bars.count) == [1, 1, 1, 0, 0, 0] && separate.dates[far] != nil && separate.dates[undated] == nil)
    #expect(separate.moved(nil, by: 1)?.row == one && separate.moved(RowPlace(row: far, group: nil), by: 1)?.row == undated)
    #expect(separate.moved(RowPlace(row: undated, group: nil), by: 1)?.row == undated && separate.line(of: RowPlace(row: three, group: nil)) == 2)

    let shared = data(true)
    #expect(shared.lines.map(\.id) == [.lane(nil, 0), .lane(nil, 1), .item(.row(RowPlace(row: undated, group: nil))), .item(.adder(nil))])
    #expect(shared.lines[0].places.map(\.row) == [one, three] && shared.lines[1].places.map(\.row) == [two] && shared.line(of: RowPlace(row: far, group: nil)) == nil)
  }

  @Test("should fold groups, and drop rows between the lines of one")
  @MainActor
  func shouldDropOnTitles() async throws {
    let bench = try await LayoutBench(.timeline)
    let one = try await bench.add("One", 0, option: 0)
    let two = try await bench.add("Two", 1, option: 0)
    let snapshot = try await bench.snapshot { $0.grouping = GroupingRule(.property(bench.priority)) }
    let low = RowGroup.Key.option(bench.priorities[0])
    let open = TimelineData(snapshot, scale: .month, around: Self.today, firstWeekday: 1, sharesLanes: false, folded: [])
    let folded = TimelineData(snapshot, scale: .month, around: Self.today, firstWeekday: 1, sharesLanes: false, folded: [low])
    #expect(open.lines.count == folded.lines.count + 3 && folded.places.isEmpty)
    let line = try #require(open.line(of: RowPlace(row: two, group: low)))
    let top = 48 + CGFloat(line) * 32
    let upper = try #require(TimelineInsertion.find(at: top + 4, head: 48, line: 32, in: open.lines, arranges: true))
    #expect(upper.insertion.spot == .before(two) && upper.insertion.group == low && upper.y == top)
    #expect(TimelineInsertion.find(at: top - 4, head: 48, line: 32, in: open.lines, arranges: true)?.insertion.spot == .after(one))
    let sorted = try #require(TimelineInsertion.find(at: top + 4, head: 48, line: 32, in: open.lines, arranges: false))
    #expect(sorted.insertion.spot == nil && sorted.y == nil)
    #expect(TimelineInsertion.find(at: 0, head: 48, line: 32, in: [], arranges: true) == nil)
  }
}
