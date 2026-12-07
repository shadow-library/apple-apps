import Foundation
import Synchronization

/// One read model over both stores: each store's part is read again after its own commits, and the model is built from the latest of the two, emitting
/// only a changed value; a slow consumer sees the newest one. `derive` runs once per content value, so a main-store commit (a progress save) never
/// repeats it.
enum StoreObservation {
  static func observe<Main: Sendable & Equatable, Content: Sendable & Equatable, Derived: Sendable, Output: Sendable & Equatable>(
    main: AsyncThrowingStream<Main, any Error>, content: AsyncThrowingStream<Content, any Error>, derive: @escaping @Sendable (Content) async throws -> Derived,
    build: @escaping @Sendable (Main, Content, Derived) async throws -> Output
  ) -> AsyncThrowingStream<Output, any Error> {
    let (stream, continuation) = AsyncThrowingStream<Output, any Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let task = Task {
      let inbox = PairInbox<Main, Content>()
      await withTaskGroup(of: Void.self) { group in
        group.addTask {
          do {
            for try await value in main { inbox.deposit { $0.main = value } }
            inbox.deposit { $0.finished = true }
          } catch {
            inbox.deposit { $0.failure = error }
          }
        }
        group.addTask {
          do {
            for try await value in content { inbox.deposit { $0.content = value } }
            inbox.deposit { $0.finished = true }
          } catch {
            inbox.deposit { $0.failure = error }
          }
        }
        var last: Output?
        var derived: (content: Content, value: Derived)?
        for await _ in inbox.wakeups {
          let state = inbox.current()
          if let failure = state.failure {
            continuation.finish(throwing: failure)
            break
          }
          if state.finished { break }
          guard let main = state.main, let content = state.content else { continue }
          do {
            let value: Derived
            if let derived, derived.content == content {
              value = derived.value
            } else {
              value = try await derive(content)
              derived = (content, value)
            }
            let output = try await build(main, content, value)
            if output != last { continuation.yield(output) }
            last = output
          } catch {
            continuation.finish(throwing: error)
            break
          }
        }
        continuation.finish()
        group.cancelAll()
      }
    }
    continuation.onTermination = { @Sendable _ in task.cancel() }
    return stream
  }
}

private struct PairState<Main: Sendable, Content: Sendable>: Sendable {
  var main: Main?
  var content: Content?
  var failure: (any Error)?
  var finished = false
}

private final class PairInbox<Main: Sendable, Content: Sendable>: Sendable {
  let wakeups: AsyncStream<Void>
  private let signal: AsyncStream<Void>.Continuation
  private let state = Mutex(PairState<Main, Content>())

  init() {
    (wakeups, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
  }

  func deposit(_ change: (inout PairState<Main, Content>) -> Void) {
    state.withLock { change(&$0) }
    signal.yield()
  }

  func current() -> PairState<Main, Content> {
    state.withLock { $0 }
  }
}
