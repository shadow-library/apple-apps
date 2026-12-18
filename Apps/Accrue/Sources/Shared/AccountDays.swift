import AccrueCore
import Foundation
import ShadowStore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

nonisolated enum AccountDays {
  private enum Signal: Sendable {
    case zone(AccountZone)
    case recheck
    case ended((any Error)?)
  }

  static var clockChanges: [Notification.Name] {
    #if os(macOS)
      [.NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
    #else
      [UIApplication.significantTimeChangeNotification, .NSSystemTimeZoneDidChange]
    #endif
  }

  /// The account's day, then every later one: when it turns, when the account's zone changes, and when the device's clock or zone does, which a wait for
  /// midnight does not notice.
  static func observe(in store: VaultStore, clock: AccrueClock, clockChanges: [Notification.Name] = clockChanges) -> AsyncThrowingStream<AccrueToday, any Error> {
    AsyncThrowingStream { days in
      let (signals, signal) = AsyncStream.makeStream(of: Signal.self)
      let zones = Task {
        do {
          for try await zone in store.observeReads({ transaction in try AccountZone.load(in: transaction) }) { signal.yield(.zone(zone)) }
          signal.yield(.ended(nil))
        } catch {
          signal.yield(.ended(error))
        }
      }
      let changes = clockChanges.map { name in
        Task { for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) { signal.yield(.recheck) } }
      }
      let follower = Task {
        await follow(signals, clock: clock, recheck: { signal.yield(.recheck) }, into: days)
      }
      days.onTermination = { _ in
        zones.cancel()
        for change in changes { change.cancel() }
        follower.cancel()
        signal.finish()
      }
    }
  }

  private static func follow(
    _ signals: AsyncStream<Signal>, clock: AccrueClock, recheck: @escaping @Sendable () -> Void, into days: AsyncThrowingStream<AccrueToday, any Error>.Continuation
  ) async {
    var zone: AccountZone?
    var shown: AccrueToday?
    var midnight: Task<Void, any Error>?
    defer { midnight?.cancel() }
    for await signal in signals {
      switch signal {
      case .zone(let read): zone = read
      case .recheck: break
      case .ended(let error): return days.finish(throwing: error)
      }
      guard let zone else { continue }
      do {
        let today = try clock.today(in: zone)
        if today != shown {
          shown = today
          days.yield(today)
        }
        midnight?.cancel()
        guard let turn = try clock.nextDay(after: today, in: zone) else { continue }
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
