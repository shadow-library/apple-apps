import AccrueCore
import Foundation
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("AccountDays", TestTimeLimit.standard)
struct AccountDaysTests {
  private static let kiritimati = "Pacific/Kiritimati"

  private let clock = TestClock(day: 0, minute: 720)
  private let waits = HeldWaits()
  private let clockChanged = Notification.Name("AccountDaysTests.clockChanged.\(UUID().uuidString)")
  private let days = Recorded<AccrueToday>()

  private var account: AccrueToday { today(0) }

  private func today(_ day: Int, in zone: String = "UTC") -> AccrueToday {
    AccrueToday(date: TestClock.day(day), source: .account(zone))
  }

  private func context(zone: String? = "UTC") async throws -> AccrueScreenContext {
    let context = try AccrueScreenContext.inMemory(clock: clock.accrue(deviceZone: TestClock.berlin))
    let settings = AccountSettingsRecord(defaultCurrency: MoneyFixture.euro, enabledCurrencies: [MoneyFixture.euro], timeZone: zone)
    try await context.writer.write { _, transaction in _ = try settings.create(in: &transaction) }
    return context
  }

  private func observe(_ store: VaultStore, waitUntil: (@Sendable (Date) async throws -> Void)? = nil) -> Task<Void, any Error> {
    let stream = AccountDays.observe(in: store, clock: clock.accrue(deviceZone: TestClock.berlin, waitUntil: waitUntil ?? waits.wait), clockChanges: [clockChanged])
    let days = days
    return Task { for try await today in stream { days.append(today) } }
  }

  @Test("should give the account's day at once and wait for its midnight, not the device's")
  func startsWithToday() async throws {
    let context = try await context()
    let observing = observe(context.store)
    defer { observing.cancel() }

    try await TestClock.until("the first wait") { waits.deadlines.count == 1 && days.values.count == 1 }

    #expect(days.values == [account])
    #expect(waits.deadlines == [TestClock.date(day: 1, minute: 0)], "UTC's midnight, not Berlin's")
  }

  @Test("should give the next day once the wait for midnight ends, and wait for the one after")
  func turnsTheDay() async throws {
    let context = try await context()
    let clock = clock
    let waited = Recorded<Date>()
    let observing = observe(context.store) { deadline in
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

  @Test("should follow the account to its new zone's day and midnight, and say nothing when another setting changes")
  func followsTheZone() async throws {
    let context = try await context()
    let observing = observe(context.store)
    defer { observing.cancel() }
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    _ = try await context.writer.write { _, transaction in
      try AccountSettingsRecord.edit(AccrueKey.accountSettings.ref, in: &transaction) { $0.enabledCurrencies = [MoneyFixture.euro, MoneyFixture.krone] }
    }
    try await MoneyFixture.setZone(context, Self.kiritimati)

    try await TestClock.until("the new zone's day") { days.values.count == 2 }
    #expect(days.values == [account, today(1, in: Self.kiritimati)], "noon in UTC is two in the morning of the next day at UTC+14")
    try await TestClock.until("the new zone's midnight") { waits.deadlines.last == TestClock.date(day: 1, minute: 600) }
    try await TestClock.until("the wait for the old midnight to be given up") { waits.cancelled >= 1 }
  }

  @Test("should follow the device's day while the account has no zone or one this device does not know")
  func followsTheDeviceWithoutAZone() async throws {
    let context = try await context(zone: nil)
    let observing = observe(context.store)
    defer { observing.cancel() }
    try await TestClock.until("the device's day") { waits.deadlines.count == 1 && days.values.count == 1 }
    #expect(waits.deadlines == [TestClock.date(day: 0, minute: 1_380)], "Berlin's midnight is an hour before UTC's in March")

    try await MoneyFixture.setZone(context, "Mars/Olympus")

    try await TestClock.until("the unknown zone") { days.values.count == 2 }
    #expect(days.values == [AccrueToday(date: TestClock.day(0), source: .device), AccrueToday(date: TestClock.day(0), source: .unknownZone("Mars/Olympus"))])
  }

  @Test("should read the day again when the device's clock changes, which no wait for midnight notices")
  func followsAClockChange() async throws {
    let context = try await context()
    let observing = observe(context.store)
    defer { observing.cancel() }
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    clock.set(day: 2, minute: 360)
    try await TestClock.until("the clock change") {
      NotificationCenter.default.post(name: clockChanged, object: nil)
      return days.values.count == 2
    }

    #expect(days.values == [account, today(2)])
    try await TestClock.until("the new midnight") { waits.deadlines.last == TestClock.date(day: 3, minute: 0) }
    try await TestClock.until("the old wait to be given up") { waits.cancelled >= 1 }
  }

  @Test("should give nothing for a clock change within the same day, and wait for midnight afresh")
  func staysQuietWithinTheDay() async throws {
    let context = try await context()
    let observing = observe(context.store)
    defer { observing.cancel() }
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    clock.set(day: 0, minute: 900)
    try await TestClock.until("a fresh wait") {
      NotificationCenter.default.post(name: clockChanged, object: nil)
      return waits.deadlines.count >= 2
    }

    #expect(days.values == [account])
    #expect(Set(waits.deadlines) == [TestClock.date(day: 1, minute: 0)])
  }

  @Test("should give up its wait and follow nothing more once its observer is cancelled")
  func stopsWhenCancelled() async throws {
    let context = try await context()
    let observing = observe(context.store)
    try await TestClock.until("today") { waits.deadlines.count == 1 && days.values.count == 1 }

    observing.cancel()

    try await TestClock.until("the wait to be given up") { waits.cancelled == 1 }
    try await MoneyFixture.setZone(context, Self.kiritimati)
    NotificationCenter.default.post(name: clockChanged, object: nil)
    try await Task.sleep(for: .milliseconds(200))
    #expect(days.values == [account])
    #expect(waits.deadlines.count == 1)
  }
}
