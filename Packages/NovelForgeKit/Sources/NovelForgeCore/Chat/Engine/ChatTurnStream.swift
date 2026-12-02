import Foundation
import ShadowAI
import ShadowCore
import ShadowStore
import Synchronization

/// What a turn shows and records while it runs: one emitter and one event log for the whole turn (each model call has its own relay), the trace, and the
/// last request sent. Each subscriber first receives everything this run showed and then every event, in order, through a `StreamOutbox` that hands them
/// out after the lock; frames and the request are written only when the engine flushes, at a round's end, at the end and every few seconds, since every
/// store write wakes every observer.
final class ChatTurnStream: Sendable {
  private struct State {
    var emitter = TurnStreamEmitter()
    var log: TurnEventLog
    var trace: TurnTraceCollector
    var attempt: StructuredAttempt?
    /// Frames taken for a write that failed, sent again first.
    var unsent: [TurnFrame] = []
    var shown: [TurnStreamEvent] = []
    var subscribers: [UUID: AsyncStream<TurnStreamEvent>.Continuation] = [:]
    var isClosed = false
    var outbox = StreamOutbox<TurnStreamEvent>()

    mutating func show(_ events: [TurnStreamEvent]) {
      shown += events
      for event in events { outbox.queue(event, to: subscribers.values) }
    }
  }

  struct Pending: Sendable {
    let frames: [TurnFrame]
    let attempt: StructuredAttempt?

    var isEmpty: Bool { frames.isEmpty && attempt == nil }
  }

  /// The sequence of the last frame stored before this run began.
  let startSequence: Int
  private let state: Mutex<State>
  private let now: @Sendable () -> Double

  init(after lastSequence: Int, sources: [TurnTraceSource], now: @escaping @Sendable () -> Double) {
    startSequence = lastSequence
    self.now = now
    state = Mutex(State(log: TurnEventLog(after: lastSequence), trace: TurnTraceCollector(at: now(), carrying: sources)))
  }

  /// `earlier` comes first, then everything this run has shown, then each event as it is shown; it ends with the run.
  func subscribe(after earlier: [TurnStreamEvent] = []) -> AsyncStream<TurnStreamEvent> {
    let (events, continuation) = AsyncStream.makeStream(of: TurnStreamEvent.self)
    let id = UUID()
    continuation.onTermination = { [weak self] _ in self?.unsubscribe(id) }
    state.withLock { state in
      for event in earlier + state.shown { state.outbox.queue(event, to: continuation) }
      if state.isClosed {
        state.outbox.queueFinish(of: continuation)
      } else {
        state.subscribers[id] = continuation
      }
    }
    deliver()
    return events
  }

  func emit(_ event: TurnStreamEvent) {
    state.withLock { state in
      state.log.record(event)
      state.show([event])
    }
    deliver()
  }

  /// A relay's events, as the trace observes them before the emitter decides what reaches the stream (chat.service.ts:315).
  func relay(_ events: [ReplyStreamEvent]) {
    guard !events.isEmpty else { return }
    let at = now()
    state.withLock { state in
      for event in events { state.trace.observe(event, at: at) }
      let shown = state.emitter.relay(events)
      state.log.record(shown)
      state.show(shown)
    }
    deliver()
  }

  // chat.service.ts:316
  func supersede() {
    state.withLock { state in
      state.emitter.supersedeOnNextDelta()
      state.trace.supersedeOnNextWrite()
    }
  }

  func lookupStarted() {
    let at = now()
    state.withLock { $0.trace.lookupStarted(at: at) }
  }

  func lookupSettled(_ trace: ChatLookupTrace, tool: String) {
    let at = now()
    state.withLock { $0.trace.lookupSettled(tool: tool, args: trace.args, status: trace.status, at: at) }
  }

  func sent(_ attempt: StructuredAttempt) {
    state.withLock { $0.attempt = attempt }
  }

  var sources: [TurnTraceSource] { state.withLock { $0.trace.recorded } }

  func finishTrace() -> JSONValue {
    let at = now()
    return state.withLock { $0.trace.finish(at: at) }
  }

  /// The frames and request not yet written.
  func take() -> Pending {
    state.withLock { state in
      let pending = Pending(frames: state.unsent + state.log.takeFrames(), attempt: state.attempt)
      state.unsent = []
      state.attempt = nil
      return pending
    }
  }

  /// Gives back what a failed write took, so the next write stores it and no sequence is skipped.
  func requeue(_ pending: Pending) {
    state.withLock { state in
      state.unsent = pending.frames + state.unsent
      if state.attempt == nil { state.attempt = pending.attempt }
    }
  }

  func close() {
    state.withLock { state in
      state.isClosed = true
      state.outbox.queueFinish(of: state.subscribers.values)
      state.subscribers = [:]
    }
    deliver()
  }

  private func unsubscribe(_ id: UUID) {
    _ = state.withLock { $0.subscribers.removeValue(forKey: id) }
  }

  private func deliver() {
    StreamOutbox.deliver(from: state, \.outbox)
  }
}
