import AccrueCore

extension DayClock {
  func utcOffsetMinutes(at instantMillis: Int64) throws -> Int {
    let fields = try zonedFields(at: instantMillis)
    let wallSeconds = Int64(fields.date.daysSinceEpoch) * 86_400 + Int64(fields.minuteOfDay * 60 + fields.second)
    let seconds = instantMillis >= 0 ? instantMillis / 1000 : -((999 - instantMillis) / 1000)
    return Int(wallSeconds - seconds) / 60
  }

  func dayLengthMinutes(_ date: LocalDate) throws -> Int {
    guard let next = date.adding(days: 1) else { throw CalendarError.dateOutOfRange }
    return Int(try startOfDay(next) - startOfDay(date)) / 60_000
  }
}
