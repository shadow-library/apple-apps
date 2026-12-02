import Foundation
import Synchronization
import Testing

@testable import ShadowSyncRuntime

@Suite("SyncStatusFeed", TestTimeLimit.quick)
struct SyncStatusFeedTests {
  @Test func shouldNeverDeadlockWhenASubscriberIsCancelledWhileAStatusIsPublished() async {
    #expect(await FeedRaces.cancelWhilePublishing(rounds: 50, limit: .seconds(60)), "publishing and cancelling a subscriber at once deadlocked")
  }

  @Test func shouldNeverDeadlockWhenASubscriberJoinsAndIsCancelledWhileAStatusIsPublished() async {
    #expect(await FeedRaces.joinAndCancelWhilePublishing(rounds: 50, limit: .seconds(60)), "joining, publishing and cancelling a subscriber at once deadlocked")
  }

  @Test func shouldHandEachSubscriberTheCurrentStatusAndThenEveryChangeInOrder() async {
    let feed = SyncStatusFeed(.off)
    let stream = feed.stream()
    feed.publish(.syncing)
    feed.publish(.upToDate)
    feed.finish()

    var seen: [SyncStatus] = []
    for await status in stream { seen.append(status) }

    #expect(seen == [.off, .syncing, .upToDate])
  }

  @Test func shouldHandEverySubscriberThatJoinsWhileStatusesChangeTheStatusCurrentAtJoiningAndThenEachChange() async {
    let cycle: [SyncStatus] = [.off, .syncing, .upToDate]
    let feed = SyncStatusFeed(cycle[0])
    let publisher = Task.detached {
      for step in 1...300_000 { feed.publish(cycle[step % cycle.count]) }
      feed.finish()
    }
    let joiners = (0..<8).map { _ in
      Task.detached {
        let next = { (status: SyncStatus) in cycle[((cycle.firstIndex(of: status) ?? 0) + 1) % cycle.count] }
        var outOfOrder = 0
        var seen: [SyncStatus]
        repeat {
          seen = await Task { await Self.firstStatuses(3, of: feed.stream()) }.value
          if !zip(seen, seen.dropFirst()).allSatisfy({ next($0) == $1 }) { outOfOrder += 1 }
        } while seen.count == 3
        return outOfOrder
      }
    }
    await publisher.value
    var outOfOrder = 0
    for joiner in joiners { outOfOrder += await joiner.value }

    #expect(outOfOrder == 0, "a subscriber saw a change before the status current when it joined")
  }

  /// Leaving the loop would keep the subscriber, since the feed holds its continuation; only cancelling the reading task ends it.
  private static func firstStatuses(_ count: Int, of stream: AsyncStream<SyncStatus>) async -> [SyncStatus] {
    var statuses = stream.makeAsyncIterator()
    var seen: [SyncStatus] = []
    while seen.count < count, let status = await statuses.next() { seen.append(status) }
    withUnsafeCurrentTask { $0?.cancel() }
    _ = await statuses.next()
    return seen
  }

  @Test func shouldHandTheLastStatusAndEndToASubscriberThatJoinsAfterTheFeedFinished() async {
    let feed = SyncStatusFeed(.off)
    feed.publish(.syncing)
    feed.finish()
    feed.finish()
    feed.publish(.upToDate)

    var seen: [SyncStatus] = []
    for await status in feed.stream() { seen.append(status) }

    #expect(seen == [.syncing])
  }
}

@Suite(
  "SyncStatusFeed stress", TestTimeLimit.property,
  .enabled(if: FeedRaces.isStressRun, "thousands of rounds of the deadlock races: SHADOW_STREAM_STRESS=1 swift test --filter SyncStatusFeed"))
struct SyncStatusFeedStressTests {
  @Test func shouldNeverDeadlockOverThousandsOfCancellationsWhileStatusesArePublished() async {
    #expect(await FeedRaces.cancelWhilePublishing(rounds: 2_000, limit: .seconds(900)), "publishing and cancelling a subscriber at once deadlocked")
  }

  @Test func shouldNeverDeadlockOverThousandsOfJoinsAndCancellationsWhileStatusesArePublished() async {
    #expect(await FeedRaces.joinAndCancelWhilePublishing(rounds: 2_000, limit: .seconds(900)), "joining, publishing and cancelling a subscriber at once deadlocked")
  }
}

private enum FeedRaces {
  static let isStressRun = ProcessInfo.processInfo.environment["SHADOW_STREAM_STRESS"] != nil

  static func cancelWhilePublishing(rounds: Int, limit: Duration) async -> Bool {
    let feed = SyncStatusFeed(.off)
    let race = Task.detached {
      for _ in 0..<rounds {
        let stream = feed.stream()
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)
        let consumer = Task.detached {
          var updates = stream.makeAsyncIterator()
          _ = await updates.next()
          didStart.yield()
          while await updates.next() != nil {}
        }
        for await _ in started { break }
        let publisher = Task.detached {
          for step in 0..<200 { feed.publish(step.isMultiple(of: 2) ? .syncing : .upToDate) }
        }
        consumer.cancel()
        await publisher.value
        await consumer.value
      }
      return true
    }
    return await first(of: race, orFalseAfter: limit)
  }

  static func joinAndCancelWhilePublishing(rounds: Int, limit: Duration) async -> Bool {
    let feed = SyncStatusFeed(.off)
    let race = Task.detached {
      for _ in 0..<rounds {
        let publisher = Task.detached {
          for step in 0..<200 { feed.publish(step.isMultiple(of: 2) ? .syncing : .upToDate) }
        }
        let stream = feed.stream()
        let consumer = Task.detached {
          for await _ in stream {}
        }
        consumer.cancel()
        await publisher.value
        await consumer.value
      }
      return true
    }
    return await first(of: race, orFalseAfter: limit)
  }

  /// A deadlocked task never finishes, so the race returns without waiting for it.
  private static func first(of task: Task<Bool, Never>, orFalseAfter limit: Duration) async -> Bool {
    let once = Once()
    return await withCheckedContinuation { continuation in
      let answer: @Sendable (Bool) -> Void = { value in
        if once.claim() { continuation.resume(returning: value) }
      }
      Task.detached { answer(await task.value) }
      Task.detached {
        try? await Task.sleep(for: limit)
        answer(false)
      }
    }
  }
}

private final class Once: Sendable {
  private let claimed = Mutex(false)

  func claim() -> Bool {
    claimed.withLock { claimed in
      defer { claimed = true }
      return !claimed
    }
  }
}
