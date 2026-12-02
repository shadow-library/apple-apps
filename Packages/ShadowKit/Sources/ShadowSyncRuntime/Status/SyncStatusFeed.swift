import Foundation
import ShadowCore
import Synchronization

/// Hands every subscriber the current status first and then each change, in order, through a `StreamOutbox`, never under the lock.
final class SyncStatusFeed: Sendable {
  private struct State {
    var current: SyncStatus
    var subscribers: [Int: AsyncStream<SyncStatus>.Continuation] = [:]
    var nextID = 0
    var isFinished = false
    var outbox = StreamOutbox<SyncStatus>()
  }

  private let state: Mutex<State>

  init(_ initial: SyncStatus) {
    state = Mutex(State(current: initial))
  }

  var current: SyncStatus { state.withLock { $0.current } }

  func publish(_ status: SyncStatus) {
    state.withLock { state in
      guard !state.isFinished, state.current != status else { return }
      state.current = status
      state.outbox.queue(status, to: state.subscribers.values)
    }
    deliver()
  }

  func stream() -> AsyncStream<SyncStatus> {
    let (stream, continuation) = AsyncStream.makeStream(of: SyncStatus.self, bufferingPolicy: .unbounded)
    let id = state.withLock { state in
      defer { state.nextID += 1 }
      return state.nextID
    }
    continuation.onTermination = { [weak self] _ in self?.remove(id) }
    state.withLock { state in
      state.outbox.queue(state.current, to: continuation)
      if state.isFinished {
        state.outbox.queueFinish(of: continuation)
      } else {
        state.subscribers[id] = continuation
      }
    }
    deliver()
    return stream
  }

  func finish() {
    state.withLock { state in
      state.isFinished = true
      state.outbox.queueFinish(of: state.subscribers.values)
      state.subscribers = [:]
    }
    deliver()
  }

  private func remove(_ id: Int) {
    state.withLock { _ = $0.subscribers.removeValue(forKey: id) }
  }

  private func deliver() {
    StreamOutbox.deliver(from: state, \.outbox)
  }
}
