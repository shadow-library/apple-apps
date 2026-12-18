import AccrueCore
import Foundation
import ShadowStore
import Synchronization
import Testing

@testable import Accrue

nonisolated final class TestClock: Sendable {
  static let day0 = LocalDate(isoString: "2026-03-02")!
  static let utc = TimeZone(identifier: "UTC")!
  static let berlin = TimeZone(identifier: "Europe/Berlin")!

  private let current: Mutex<Date>

  init(_ start: Date) {
    current = Mutex(start)
  }

  convenience init(day: Int, minute: Int) {
    self.init(Self.date(day: day, minute: minute))
  }

  var now: @Sendable () -> Date { { self.current.withLock { $0 } } }

  func set(day: Int, minute: Int) {
    current.withLock { $0 = Self.date(day: day, minute: minute) }
  }

  func accrue(deviceZone: TimeZone, waitUntil: (@Sendable (Date) async throws -> Void)? = nil) -> AccrueClock {
    AccrueClock(now: now, deviceZone: { deviceZone }, waitUntil: waitUntil)
  }

  static func day(_ offset: Int) -> LocalDate {
    day0.adding(days: offset)!
  }

  static func date(day: Int, minute: Int) -> Date {
    Date(timeIntervalSince1970: Double(millis(day: day, minute: minute)) / 1000)
  }

  static func millis(day: Int, minute: Int) -> Int64 {
    try! DayClock(timeZone: utc).startOfDay(Self.day(day)) + Int64(minute) * 60_000
  }

  static func until(_ what: String, _ condition: @MainActor () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(120)
    while ContinuousClock.now < deadline {
      if try await condition() { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("timed out waiting: \(what)")
  }
}

nonisolated final class HeldWaits: Sendable {
  private let state = Mutex((deadlines: [Date](), cancelled: 0))

  var deadlines: [Date] { state.withLock { $0.deadlines } }
  var cancelled: Int { state.withLock { $0.cancelled } }

  var wait: @Sendable (Date) async throws -> Void {
    { deadline in
      self.state.withLock { $0.deadlines.append(deadline) }
      do {
        try await Task.sleep(for: .seconds(3_600))
      } catch {
        self.state.withLock { $0.cancelled += 1 }
        throw error
      }
    }
  }
}

nonisolated final class Recorded<Value: Sendable>: Sendable {
  private let recorded = Mutex<[Value]>([])

  var values: [Value] { recorded.withLock { $0 } }

  func append(_ value: Value) {
    recorded.withLock { $0.append(value) }
  }
}

nonisolated final class Flag: Sendable {
  private let value = Mutex(false)

  var isSet: Bool { value.withLock { $0 } }

  func set() {
    value.withLock { $0 = true }
  }
}

nonisolated final class ScratchDefaults {
  let defaults: UserDefaults
  private let suite = "com.shadow.apps.accrue.tests.\(UUID().uuidString)"

  init() {
    defaults = UserDefaults(suiteName: suite)!
  }

  deinit {
    defaults.removePersistentDomain(forName: suite)
  }
}

@MainActor
func until(_ what: String, _ condition: @MainActor () -> Bool) async throws {
  try await TestClock.until(what) { condition() }
}
