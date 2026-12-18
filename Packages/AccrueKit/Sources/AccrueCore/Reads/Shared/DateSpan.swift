/// An inclusive run of civil days.
public struct DateSpan: Sendable, Hashable {
  public let start: LocalDate
  public let end: LocalDate

  public init?(start: LocalDate, end: LocalDate) {
    guard start <= end else { return nil }
    self.start = start
    self.end = end
  }

  public static func trailing(_ count: Int, endingOn last: LocalDate) -> DateSpan? {
    guard count >= 1, let first = last.adding(days: 1 - count) else { return nil }
    return DateSpan(start: first, end: last)
  }

  public static func month(of date: LocalDate) -> DateSpan? {
    guard let first = LocalDate(year: date.year, month: date.month, day: 1),
      let last = LocalDate(year: date.year, month: date.month, day: LocalDate.daysInMonth(year: date.year, month: date.month))
    else { return nil }
    return DateSpan(start: first, end: last)
  }

  /// The Monday-to-Sunday week holding `date`.
  public static func mondayWeek(of date: LocalDate) -> DateSpan? {
    guard let monday = date.startOfMondayWeek, let sunday = monday.adding(days: 6) else { return nil }
    return DateSpan(start: monday, end: sunday)
  }

  public var dayCount: Int { end.days(since: start) + 1 }

  public var dates: [LocalDate] {
    (0..<dayCount).compactMap { start.adding(days: $0) }
  }

  public func contains(_ date: LocalDate) -> Bool {
    start <= date && date <= end
  }
}
