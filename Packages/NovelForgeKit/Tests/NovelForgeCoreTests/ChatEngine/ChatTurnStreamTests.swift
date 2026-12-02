import Foundation
import Synchronization
import Testing

@testable import NovelForgeCore

@Suite("Chat turn stream", TestTimeLimit.standard)
struct ChatTurnStreamTests {
  @Test func shouldNeverDeadlockWhenFollowersJoinAndAreCancelledWhileTheTurnEmits() async {
    #expect(await TurnStreamRaces.joinAndCancelWhileEmitting(rounds: 50, limit: .seconds(300)), "emitting and cancelling a follower at once deadlocked")
  }

  @Test func shouldHandEveryFollowerItsReplayThenEachEventInOrderWhileTheTurnEmits() async {
    let earlier = [TurnStreamEvent.user(message: UUID())]
    let sent = (0..<3_000).map { TurnStreamEvent.delta("\($0)") }
    for _ in 0..<10 {
      let stream = ChatTurnStream(after: 0, sources: [], now: { 0 })
      let emitter = Task.detached {
        for event in sent { stream.emit(event) }
        stream.close()
      }
      let followers = (0..<32).map { _ in
        Task.detached {
          var seen: [TurnStreamEvent] = []
          for await event in stream.subscribe(after: earlier) { seen.append(event) }
          return seen
        }
      }
      await emitter.value
      for follower in followers {
        #expect(await follower.value == earlier + sent)
      }
    }
  }

  @Test func shouldReplayAndEndAFollowerThatJoinsAfterTheTurnClosed() async {
    let stream = ChatTurnStream(after: 0, sources: [], now: { 0 })
    let earlier = [TurnStreamEvent.user(message: UUID())]
    stream.emit(.delta("Hello"))
    stream.close()
    stream.close()

    var seen: [TurnStreamEvent] = []
    for await event in stream.subscribe(after: earlier) { seen.append(event) }

    #expect(seen == earlier + [.delta("Hello")])
  }
}

@Suite(
  "Chat turn stream stress", TestTimeLimit.property,
  .enabled(if: ProjectionProperty.scale > 1, "thousands of rounds of the deadlock race: NOVELFORGE_PROPERTY_SCALE=2 swift test --filter ChatTurnStream"))
struct ChatTurnStreamStressTests {
  @Test func shouldNeverDeadlockOverThousandsOfFollowersJoiningAndCancelledWhileTheTurnEmits() async {
    #expect(await TurnStreamRaces.joinAndCancelWhileEmitting(rounds: 2_000, limit: .seconds(900)), "emitting and cancelling a follower at once deadlocked")
  }
}

private enum TurnStreamRaces {
  static func joinAndCancelWhileEmitting(rounds: Int, limit: Duration) async -> Bool {
    let race = Task.detached {
      for _ in 0..<rounds {
        let stream = ChatTurnStream(after: 0, sources: [], now: { 0 })
        stream.emit(.delta("first"))
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)
        let waiting = follow(stream.subscribe()) { didStart.yield() }
        for await _ in started { break }
        let emitter = Task.detached {
          for _ in 0..<200 { stream.emit(.delta("x")) }
        }
        let joining = follow(stream.subscribe()) {}
        waiting.cancel()
        joining.cancel()
        await emitter.value
        await waiting.value
        await joining.value
        stream.close()
      }
      return true
    }
    return await first(of: race, orFalseAfter: limit)
  }

  private static func follow(_ events: AsyncStream<TurnStreamEvent>, onFirst: @escaping @Sendable () -> Void) -> Task<Void, Never> {
    Task.detached {
      var iterator = events.makeAsyncIterator()
      _ = await iterator.next()
      onFirst()
      while await iterator.next() != nil {}
    }
  }

  /// A deadlocked task never finishes, so the race returns without waiting for it; the whole package's property tests can hold the pool for minutes.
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
