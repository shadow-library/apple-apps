/// The days a rule is due on, worked out from its first day each time, so that a rule for the 31st comes back to the 31st after a shorter month. A month without the
/// day, and a year without 29 February, take the month's last day. Weeks start on Monday, which decides which weeks a rule for every second week means. A paused
/// rule is due on no day, and neither is one of a kind only a newer build knows: a page made on a wrong day would be worse than none.
extension RecurrenceRule {
  public func isDue(on day: CivilDate) -> Bool { latest(onOrBefore: day) == day }

  /// The first day after another one that the rule is due on.
  public func next(after day: CivilDate) -> CivilDate? {
    guard isRunning, let next = first(after: day), end.map({ next <= $0 }) ?? true else { return nil }
    return next
  }

  public func latest(onOrBefore day: CivilDate) -> CivilDate? {
    let day = end.map { min($0, day) } ?? day
    guard isRunning, day >= start else { return nil }
    guard frequency == .weekly else {
      let guess = period(of: day)
      return occurrence(guess).flatMap { $0 <= day ? $0 : occurrence(guess - 1) }
    }
    let cycle = week(of: day) / interval
    for number in [cycle, cycle - 1] where number >= 0 {
      if let found = days(inCycle: number).last(where: { $0 <= day && $0 >= start }) { return found }
    }
    return nil
  }

  /// The days in a range, at most `limit` of them.
  public func occurrences(in range: ClosedRange<CivilDate>, limit: Int = 1000) -> [CivilDate] {
    var days = [CivilDate]()
    var next = isDue(on: range.lowerBound) ? range.lowerBound : next(after: range.lowerBound)
    while let day = next, day <= range.upperBound, days.count < limit {
      days.append(day)
      next = self.next(after: day)
    }
    return days
  }

  private var isRunning: Bool { !isPaused && unknownFrequency == nil }

  private func first(after day: CivilDate) -> CivilDate? {
    guard frequency == .weekly else {
      guard day >= start else { return start }
      let guess = period(of: day)
      return [guess, guess + 1].lazy.compactMap(occurrence).first { $0 > day }
    }
    let from = max(week(of: max(day, start)) / interval, 0)
    return [from, from + 1].lazy.flatMap(days(inCycle:)).first { $0 > day && $0 >= start }
  }

  /// The occurrence a day falls in or just before, counted from the first; for months and years it may be one too late.
  private func period(of day: CivilDate) -> Int {
    switch frequency {
    case .daily: (day.dayNumber - start.dayNumber) / interval
    case .weekly: week(of: day) / interval
    case .monthly: (day.monthNumber - start.monthNumber) / interval
    case .yearly: (day.year - start.year) / interval
    }
  }

  private func occurrence(_ number: Int) -> CivilDate? {
    guard number >= 0 else { return nil }
    guard number > 0 else { return start }
    // Past the last year there is, a date is held at the end, which is no occurrence.
    switch frequency {
    case .daily:
      let day = start.adding(days: number * interval)
      return day.dayNumber == start.dayNumber + number * interval ? day : nil
    case .weekly: return nil
    case .monthly: return months(number * interval)
    case .yearly: return months(number * interval * 12)
    }
  }

  private func months(_ count: Int) -> CivilDate? {
    let day = start.adding(months: count)
    return day.monthNumber == start.monthNumber + count ? day : nil
  }

  /// Weeks since the one the rule starts in.
  private func week(of day: CivilDate) -> Int { (day.startOfWeek(firstWeekday: 1).dayNumber - start.startOfWeek(firstWeekday: 1).dayNumber) / 7 }

  private func days(inCycle number: Int) -> [CivilDate] {
    let monday = start.startOfWeek(firstWeekday: 1)
    let offset = number * interval * 7
    return (weekdays.isEmpty ? [start.isoWeekday] : weekdays).compactMap { weekday in
      let day = monday.adding(days: offset + weekday - 1)
      return day.dayNumber == monday.dayNumber + offset + weekday - 1 ? day : nil
    }
  }
}

extension CivilDate {
  fileprivate var monthNumber: Int { year * 12 + month - 1 }
}
