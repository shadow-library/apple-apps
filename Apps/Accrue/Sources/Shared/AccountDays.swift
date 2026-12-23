import Foundation

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

nonisolated enum AccountDays {
  static var clockChanges: [Notification.Name] {
    #if os(macOS)
      [.NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
    #else
      [UIApplication.significantTimeChangeNotification, .NSSystemTimeZoneDidChange]
    #endif
  }

  /// The day it is on this device, then every later one: when it turns, and when the device's clock or zone changes, which a wait for midnight does not
  /// notice.
  static func observe(clock: AccrueClock, clockChanges: [Notification.Name] = clockChanges) -> AsyncThrowingStream<AccrueToday, any Error> {
    AsyncThrowingStream { days in
      let (checks, check) = AsyncStream.makeStream(of: Void.self)
      let changes = clockChanges.map { name in
        Task { for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) { check.yield() } }
      }
      let follower = Task {
        await follow(checks, clock: clock, recheck: { check.yield() }, into: days)
      }
      days.onTermination = { _ in
        for change in changes { change.cancel() }
        follower.cancel()
        check.finish()
      }
      check.yield()
    }
  }

  private static func follow(
    _ checks: AsyncStream<Void>, clock: AccrueClock, recheck: @escaping @Sendable () -> Void, into days: AsyncThrowingStream<AccrueToday, any Error>.Continuation
  ) async {
    var shown: AccrueToday?
    var midnight: Task<Void, any Error>?
    defer { midnight?.cancel() }
    for await _ in checks {
      do {
        let today = try clock.today()
        if today != shown {
          shown = today
          days.yield(today)
        }
        midnight?.cancel()
        guard let turn = try clock.nextDay(after: today) else { continue }
        midnight = Task {
          try await clock.waitUntil(turn)
          recheck()
        }
      } catch {
        return days.finish(throwing: error)
      }
    }
    days.finish()
  }
}
