import Synchronization

/// `AsyncStream` deliveries queued under their owner's lock and handed out after it is released: cancelling a waiting subscriber holds its task's status
/// lock while `onTermination` takes the owner's lock, and resuming that subscriber takes the two in the other order. Deliveries go out in the order they were
/// queued, one caller at a time, so a caller may hand out what others queued and return before its own deliveries went out. Queuing is not slowed by
/// delivery: callers that queue faster than one can hand out keep that one busy and the queue growing, so it suits events far rarer than a yield.
public struct StreamOutbox<Element: Sendable>: Sendable {
  public typealias Continuation = AsyncStream<Element>.Continuation

  enum Delivery: Sendable {
    case element(Element, to: Continuation)
    case finish(Continuation)

    func hand() {
      switch self {
      case .element(let element, let continuation): continuation.yield(element)
      case .finish(let continuation): continuation.finish()
      }
    }
  }

  private var queued: [Delivery] = []
  private var isDelivering = false

  public init() {}

  public mutating func queue(_ element: Element, to continuation: Continuation) {
    queued.append(.element(element, to: continuation))
  }

  public mutating func queue(_ element: Element, to continuations: some Sequence<Continuation>) {
    queued += continuations.map { .element(element, to: $0) }
  }

  public mutating func queueFinish(of continuation: Continuation) {
    queued.append(.finish(continuation))
  }

  public mutating func queueFinish(of continuations: some Sequence<Continuation>) {
    queued += continuations.map { .finish($0) }
  }

  /// What to hand out next: nil while another caller is handing out, or once nothing is left, which ends this caller's turn.
  mutating func take(continuing: Bool) -> [Delivery]? {
    guard continuing || !isDelivering else { return nil }
    isDelivering = !queued.isEmpty
    guard isDelivering else { return nil }
    defer { queued = [] }
    return queued
  }

  /// Called outside the lock after every section that queued.
  public static func deliver<State>(from state: borrowing Mutex<State>, _ outbox: any WritableKeyPath<State, StreamOutbox> & Sendable) {
    var continuing = false
    while let deliveries = state.withLock({ $0[keyPath: outbox].take(continuing: continuing) }) {
      continuing = true
      for delivery in deliveries { delivery.hand() }
    }
  }
}
