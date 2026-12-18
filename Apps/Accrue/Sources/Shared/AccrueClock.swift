import AccrueCore
import Foundation

/// The app's one notion of now: the trusted wall clock the store stamps changes with, the device's zone (which governs only before the account has a
/// zone) and the wait for midnight.
nonisolated struct AccrueClock: Sendable {
  static let device = AccrueClock(now: { Date() })

  let now: @Sendable () -> Date
  let deviceZone: @Sendable () -> TimeZone
  let waitUntil: @Sendable (Date) async throws -> Void

  init(
    now: @escaping @Sendable () -> Date, deviceZone: @escaping @Sendable () -> TimeZone = { TimeZone.current },
    waitUntil: (@Sendable (Date) async throws -> Void)? = nil
  ) {
    self.now = now
    self.deviceZone = deviceZone
    self.waitUntil = waitUntil ?? { date in try await Self.sleep(until: date, now: now) }
  }

  func today(in zone: AccountZone) throws(CalendarError) -> AccrueToday {
    let resolved = zone.resolve(device: deviceZone())
    return AccrueToday(date: try resolved.clock.localDate(at: Self.millis(now())), source: resolved.source)
  }

  func nextDay(after today: AccrueToday, in zone: AccountZone) throws(CalendarError) -> Date? {
    guard let tomorrow = today.date.adding(days: 1) else { return nil }
    let millis = try zone.clock(device: deviceZone()).startOfDay(tomorrow)
    return Date(timeIntervalSince1970: Double(millis) / 1000)
  }

  /// The deadline is in the trusted clock, which can differ from the device's, so the interval is measured from the trusted now. The continuous clock
  /// counts time asleep, so a device asleep past the deadline wakes late rather than early.
  static func sleep(until date: Date, now: @Sendable () -> Date) async throws {
    let interval = date.timeIntervalSince(now())
    guard interval > 0 else { return }
    try await Task.sleep(for: .milliseconds(Int64((interval * 1000).rounded(.up))), clock: .continuous)
  }

  static func millis(_ date: Date) -> Int64 {
    Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
  }
}

nonisolated extension AccrueClock {
  /// The clock a vault opens with: the trusted wall clock and the device's zone, or under a UI test the launch's (`launch(wallClock:deviceZone:in:)`).
  static func launch(wallClock: @escaping @Sendable () -> Date, deviceZone: @escaping @Sendable () -> TimeZone = { TimeZone.current }) -> AccrueClock {
    #if DEBUG
      launch(wallClock: wallClock, deviceZone: deviceZone, in: AccrueUITestMode.current)
    #else
      AccrueClock(now: wallClock, deviceZone: deviceZone)
    #endif
  }
}

/// The account's day as a screen shows it, with where its clock came from so a screen can say when this device does not know the account's zone.
nonisolated struct AccrueToday: Sendable, Hashable {
  let date: LocalDate
  let source: AccountZone.Source
}
