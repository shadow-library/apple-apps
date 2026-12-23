import AccrueCore
import Foundation
import Testing

@testable import Accrue

@MainActor
@Suite("AccountDays", TestTimeLimit.standard)
struct AccountDaysTests {
  private let clock = TestClock(day: 0, minute: 720)
  private let zone = DeviceZone(TestClock.utc)
  private let waits = HeldWaits()
  private let clockChanged = Notification.Name("AccountDaysTests.clockChanged.\(UUID().uuidString)")
  private let days = Recorded<AccrueToday>()

  private func today(_ day: Int) -> AccrueToday {
    AccrueToday(date: TestClock.day(day))
  }

  private func observe(waitUntil: (@Sendable (Date) async throws -> Void)? = nil) -> Task<Void, any Error> {
    let zone = zone
    let accrue = AccrueClock(now: clock.now, deviceZone: { zone.value }, waitUntil: waitUntil ?? waits.wait)
    let stream = AccountDays.observe(clock: accrue, clockChanges: [clockChanged])
    let days = days
    return Task { for try await today in stream { days.append(today) } }
  }

  @Test("should give the device's day at once and wait for its midnight")
  func startsWithToday() async throws {
    let observing = observe()
    defer { observing.cancel() }

    try await TestClock.until("the first wait") { waits.deadlines.count == 1 && days.values.count == 1 }

    #expect(days.values == [today(0)])
    #expect(waits.deadlines == [TestClock.date(day: 1, minute: 0)])
  }

  @Test("should give the next day once the wait for midnight ends, and wait for the one after")
  func turnsTheDay() async throws {
    let clock = clock
    let waited = Recorded<Date>()
    let observing = observe { deadline in
      waited.append(deadline)
      while clock.now() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }
    defer { observing.cancel() }
    try await TestClock.until("today") { days.values.count == 1 && waited.values.count == 1 }

    clock.set(day: 1, minute: 0)
    try await TestClock.until("tomorrow") { waited.values.count == 2 }
    clock.set(day: 2, minute: 0)
    try await TestClock.until("the day after") { waited.values.count == 3 && days.values.count == 3 }

    #expect(days.values == [today(0), today(1), today(2)])
    #expect(waited.values == [1, 2, 3].map { TestClock.date(day: $0, minute: 0) })
  }

  @Test("should follow the device to a new zone's day and midnight")
  func followsTheZone() async throws {
    let observing = observe()
    defer { observing.cancel() }
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    zone.set(try #require(TimeZone(identifier: "Pacific/Kiritimati")))
    try await TestClock.until("the new zone's day") {
      NotificationCenter.default.post(name: clockChanged, object: nil)
      return days.values.count == 2
    }

    #expect(days.values == [today(0), today(1)], "noon in UTC is two in the morning of the next day at UTC+14")
    try await TestClock.until("the new zone's midnight") { waits.deadlines.last == TestClock.date(day: 1, minute: 600) }
    try await TestClock.until("the wait for the old midnight to be given up") { waits.cancelled >= 1 }
  }

  @Test("should read the day again when the device's clock changes, which no wait for midnight notices")
  func followsAClockChange() async throws {
    let observing = observe()
    defer { observing.cancel() }
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    clock.set(day: 2, minute: 360)
    try await TestClock.until("the clock change") {
      NotificationCenter.default.post(name: clockChanged, object: nil)
      return days.values.count == 2
    }

    #expect(days.values == [today(0), today(2)])
    try await TestClock.until("the new midnight") { waits.deadlines.last == TestClock.date(day: 3, minute: 0) }
    try await TestClock.until("the old wait to be given up") { waits.cancelled >= 1 }
  }

  @Test("should give nothing for a clock change within the same day, and wait for midnight afresh")
  func staysQuietWithinTheDay() async throws {
    let observing = observe()
    defer { observing.cancel() }
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    clock.set(day: 0, minute: 900)
    try await TestClock.until("a fresh wait") {
      NotificationCenter.default.post(name: clockChanged, object: nil)
      return waits.deadlines.count >= 2
    }

    #expect(days.values == [today(0)])
    #expect(Set(waits.deadlines) == [TestClock.date(day: 1, minute: 0)])
  }

  @Test("should give up its wait and follow nothing more once its observer is cancelled")
  func stopsWhenCancelled() async throws {
    let observing = observe()
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    observing.cancel()

    try await TestClock.until("the wait to be given up") { waits.cancelled == 1 }
    NotificationCenter.default.post(name: clockChanged, object: nil)
    try await Task.sleep(for: .milliseconds(200))
    #expect(days.values == [today(0)])
    #expect(waits.deadlines.count == 1)
  }
}
