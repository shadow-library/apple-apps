import Foundation
import Synchronization
import Testing

@testable import ShadowCore

@Suite("StreamOutbox", TestTimeLimit.quick)
struct StreamOutboxTests {
  @Test func shouldLeaveWhatIsQueuedDuringAHandOutToTheCallerHandingOut() async {
    let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
    var outbox = StreamOutbox<Int>()
    outbox.queue(1, to: continuation)
    let first = outbox.take(continuing: false)
    outbox.queue(2, to: continuation)
    let latecomer = outbox.take(continuing: false)
    let second = outbox.take(continuing: true)
    let done = outbox.take(continuing: true)
    outbox.queue(3, to: continuation)
    outbox.queueFinish(of: continuation)
    let third = outbox.take(continuing: false)

    #expect(latecomer == nil && done == nil)
    for delivery in (first ?? []) + (second ?? []) + (third ?? []) { delivery.hand() }
    #expect(await Array(stream) == [1, 2, 3])
  }

  @Test func shouldHandEveryQueuedElementToEachContinuationInTheOrderQueued() async {
    let owner = Owner()
    let streams = (0..<8).map { _ in AsyncStream.makeStream(of: Int.self) }
    let continuations = streams.map(\.1)
    await withTaskGroup(of: Void.self) { group in
      for (index, continuation) in continuations.enumerated() {
        group.addTask {
          for value in 0..<2_000 {
            owner.state.withLock { $0.outbox.queue(value, to: continuation) }
            if value.isMultiple(of: index + 1) { owner.deliver() }
          }
          owner.state.withLock { $0.outbox.queueFinish(of: continuation) }
          owner.deliver()
        }
      }
    }
    for (stream, _) in streams {
      #expect(await Array(stream) == Array(0..<2_000))
    }
  }

  @Test func shouldFinishAfterTheElementsQueuedBeforeAndDropThoseQueuedAfter() async {
    let owner = Owner()
    let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
    continuation.onTermination = { _ in owner.state.withLock { $0.wasTerminated = true } }
    owner.state.withLock { state in
      state.outbox.queue(1, to: continuation)
      state.outbox.queue(2, to: [continuation])
      state.outbox.queueFinish(of: [continuation])
      state.outbox.queue(3, to: continuation)
    }
    owner.deliver()

    #expect(await Array(stream) == [1, 2])
    #expect(owner.state.withLock { $0.wasTerminated })
  }
}

private final class Owner: Sendable {
  struct State {
    var outbox = StreamOutbox<Int>()
    var wasTerminated = false
  }

  let state = Mutex(State())

  func deliver() {
    StreamOutbox.deliver(from: state, \.outbox)
  }
}

extension Array where Element: Sendable {
  fileprivate init(_ stream: AsyncStream<Element>) async {
    var elements: [Element] = []
    for await element in stream { elements.append(element) }
    self = elements
  }
}
