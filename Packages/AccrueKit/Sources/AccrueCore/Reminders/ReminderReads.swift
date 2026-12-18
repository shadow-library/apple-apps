import Foundation
import ShadowStore

public enum ReminderReads {
  private static let longestSleep: TimeInterval = 3600

  /// Sleeps in stretches measured against the wall clock, so a device that slept or whose clock was set wakes within one stretch of the instant.
  public static func sleep(until instant: Date) async throws {
    while true {
      let left = instant.timeIntervalSinceNow
      guard left > 0 else { return }
      try await Task.sleep(for: .seconds(min(left, longestSleep)))
    }
  }

  public static func plan(in store: VaultStore, query: ReminderQuery, now: Date) async throws(AccrueReadError) -> ReminderPlan {
    ReminderPlan.make(try await sources(in: store), query: query, now: now)
  }

  public static func sources(in store: VaultStore) async throws(AccrueReadError) -> ReminderSources {
    try await readCall { () async throws(StoreError) in try await store.read { transaction in try ReminderSources.load(in: transaction) } }
  }

  /// Emits the plan, then again whenever a commit changes it (a record written here or merged from another device) and at its `changesAt`,
  /// when a reminder has fired or the day has turned. A plan equal to the last one is not emitted again.
  public static func observePlan(
    in store: VaultStore, query: ReminderQuery, now: @escaping @Sendable () -> Date = { Date() },
    waitUntil: @escaping @Sendable (Date) async throws -> Void = ReminderReads.sleep(until:)
  ) -> AsyncThrowingStream<ReminderPlan, any Error> {
    let reads = store.observeReads { transaction in try ReminderSources.load(in: transaction) }
    let (stream, continuation) = AsyncThrowingStream<ReminderPlan, any Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let task = Task {
      let (events, sink) = AsyncStream<PlanEvent>.makeStream()
      let reader = Task {
        do {
          for try await sources in reads { sink.yield(.sources(sources)) }
          sink.yield(.finished)
        } catch {
          sink.yield(.failed(error))
        }
      }
      var timer: Task<Void, Never>?
      defer {
        reader.cancel()
        timer?.cancel()
      }
      var latest: ReminderSources?
      var last: ReminderPlan?
      for await event in events {
        switch event {
        case .sources(let sources): latest = sources
        case .tick: break
        case .failed(let error):
          continuation.finish(throwing: AccrueReadError(observed: error))
          return
        case .finished:
          continuation.finish()
          return
        }
        guard let latest else { continue }
        let plan = ReminderPlan.make(latest, query: query, now: now())
        timer?.cancel()
        if plan != last { continuation.yield(plan) }
        last = plan
        let changesAt = plan.changesAt
        timer = Task {
          guard (try? await waitUntil(changesAt)) != nil, !Task.isCancelled else { return }
          sink.yield(.tick)
        }
      }
      continuation.finish()
    }
    continuation.onTermination = { @Sendable _ in task.cancel() }
    return stream
  }
}

private enum PlanEvent: Sendable {
  case sources(ReminderSources)
  case tick
  case failed(any Error)
  case finished
}
