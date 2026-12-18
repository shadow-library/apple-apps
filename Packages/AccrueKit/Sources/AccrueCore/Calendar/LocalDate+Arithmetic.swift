extension LocalDate {
  static let monthsPerYear = 12

  public static func clampedToMonthEnd(year: Int, month: Int, day: Int) -> LocalDate? {
    guard (1...12).contains(month), day >= 1 else { return nil }
    return LocalDate(year: year, month: month, day: min(day, daysInMonth(year: year, month: month)))
  }

  static func clampedToMonthEnd(monthIndex: Int, day: Int) -> LocalDate? {
    guard (earliest.monthIndex...latest.monthIndex).contains(monthIndex) else { return nil }
    return clampedToMonthEnd(year: floorDivide(monthIndex, monthsPerYear), month: floorModulo(monthIndex, monthsPerYear) + 1, day: day)
  }

  public var monthIndex: Int { year * Self.monthsPerYear + month - 1 }

  public func adding(months: Int) -> LocalDate? {
    let (shifted, overflow) = monthIndex.addingReportingOverflow(months)
    return overflow ? nil : Self.clampedToMonthEnd(monthIndex: shifted, day: day)
  }

  public var startOfMondayWeek: LocalDate? { LocalDate(daysSinceEpoch: mondayDay) }

  var mondayDay: Int { daysSinceEpoch - (weekday.rawValue - 1) }

  static func floorModulo(_ value: Int, _ modulus: Int) -> Int {
    value - floorDivide(value, modulus) * modulus
  }
}
