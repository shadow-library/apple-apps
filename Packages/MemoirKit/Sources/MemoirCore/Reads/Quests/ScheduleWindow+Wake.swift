extension ScheduleWindow {
  private static let wakeDayMinutes = 1440

  public func minutesUntilSleep(from minute: Int) -> Int {
    if end > start { return end - minute }
    return minute < end ? end - minute : end + Self.wakeDayMinutes - minute
  }
}
