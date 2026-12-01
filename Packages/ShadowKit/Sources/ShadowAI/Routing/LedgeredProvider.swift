import Foundation
import OSLog
import ShadowStore
import Synchronization

public typealias ModelCallBeginHook = @Sendable (_ call: UUID, _ transaction: inout WriteTransaction) throws -> Void

public typealias ModelOutputObserver = @Sendable (ModelOutputEvent) -> Void

/// What a ledgered stream reports about its output, per attempt: `started`, then `delta`s, then one `finished`. A retried attempt finishes as `.failed` and a new
/// `started` follows under the same `call`, so a consumer keeping a monotone total sums finished attempts and takes the maximum with the live one.
public enum ModelOutputEvent: Sendable, Equatable {
  case started(call: UUID, maxOutputTokens: Int)
  /// An estimate of ceil(UTF-8 bytes / 4), at least one for a non-empty delta, which undercounts non-Latin text so progress never runs ahead of the reply.
  case delta(call: UUID, estimatedTokens: Int)
  /// `outputTokens` is the provider's reported usage when `outcome` is `.completed` and it arrived, otherwise the running estimate.
  case finished(call: UUID, outputTokens: Int, outcome: ModelOutputOutcome)
}

public enum ModelOutputOutcome: Sendable, Equatable {
  case completed
  case failed
  case cancelled
}

public enum ModelCallHooks {
  /// Seen by every stream the task creates, repair re-asks and retried attempts included; unset, a stream does no extra work.
  @TaskLocal public static var output: ModelOutputObserver?

  /// Runs inside the write that begins each ledger call, for every stream the task opens (repair retries included), before anything is sent: a throw rolls
  /// that write back and ends the stream unsent with `ModelError.notRecorded`.
  @TaskLocal public static var begin: ModelCallBeginHook?
}

final class CallJournal: Sendable {
  /// A second journal for the streams one structured call creates, so concurrent calls on one `RoutedCall` each know their own ids.
  @TaskLocal static var collector: CallJournal?

  private struct State {
    var ids: [UUID] = []
    var entries: [ModelCallEntry] = []
    var open = 0
    var waiters: [CheckedContinuation<Void, Never>] = []
  }

  private let state = Mutex(State())

  var ids: [UUID] { state.withLock { $0.ids } }

  var entries: [ModelCallEntry] { state.withLock { $0.entries } }

  func opened() {
    state.withLock { $0.open += 1 }
  }

  func closed() {
    let waiters = state.withLock { state in
      state.open -= 1
      guard state.open == 0 else { return [CheckedContinuation<Void, Never>]() }
      defer { state.waiters = [] }
      return state.waiters
    }
    for waiter in waiters { waiter.resume() }
  }

  func settled() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      let isSettled = state.withLock { state in
        guard state.open > 0 else { return true }
        state.waiters.append(continuation)
        return false
      }
      if isSettled { continuation.resume() }
    }
  }

  func began(_ id: UUID) {
    state.withLock { $0.ids.append(id) }
  }

  func recorded(_ entries: [ModelCallEntry]) {
    state.withLock { $0.entries += entries }
  }
}

struct OutputProgress {
  let observer: ModelOutputObserver?
  let call: UUID
  private var tokens = 0
  private var isOpen = false

  init(_ observer: ModelOutputObserver?, call: UUID) {
    self.observer = observer
    self.call = call
  }

  mutating func begin(maxOutputTokens: Int) {
    guard let observer else { return }
    tokens = 0
    isOpen = true
    observer(.started(call: call, maxOutputTokens: maxOutputTokens))
  }

  mutating func add(_ text: String) {
    guard let observer, isOpen, !text.isEmpty else { return }
    let estimate = (text.utf8.count + 3) / 4
    tokens += estimate
    observer(.delta(call: call, estimatedTokens: estimate))
  }

  mutating func end(_ outcome: ModelOutputOutcome, reported: Int? = nil) {
    guard let observer, isOpen else { return }
    isOpen = false
    observer(.finished(call: call, outputTokens: reported ?? tokens, outcome: outcome))
  }
}

struct CallLedger: Sendable {
  let store: VaultStore
  let catalog: ModelCatalog
  let host: String
  let route: ModelRoute
  let now: @Sendable () -> Date
  let makeID: @Sendable () -> UUID
  let journal = CallJournal()

  func start() -> ModelCallStart {
    let millis = Int64((now().timeIntervalSince1970 * 1_000).rounded(.down))
    return ModelCallStart(id: makeID(), provider: host, model: route.model, task: route.task, pace: route.pace, startedMillis: millis)
  }

  func begin(_ call: ModelCallStart, hook: ModelCallBeginHook?) async throws(StoreError) {
    try await store.write { transaction in
      try Ledger.begin(call, in: &transaction)
      try hook?(call.id, &transaction)
    }
    journal.began(call.id)
  }

  func identify(_ call: ModelCallStart, requestID: String?, generationID: String?) async {
    let outcome = await uncancellable { transaction throws(StoreError) in try Ledger.identify(id: call.id, requestID: requestID, generationID: generationID, in: &transaction) }
    guard case .failure(let failure) = outcome else { return }
    TaskRouter.logger.error("Could not record a call's ids call=\(call.id.uuidString, privacy: .private(mask: .hash)) code=\(failure.code, privacy: .public)")
  }

  func finish(_ call: ModelCallStart, events: [ModelEvent], endedWith error: ModelError?) async {
    let catalog = catalog
    await close(call) { transaction throws(StoreError) in try Ledger.finish(call, events: events, endedWith: error, catalog: catalog, in: &transaction) }
  }

  func abandon(_ call: ModelCallStart, events: [ModelEvent]) async {
    let catalog = catalog
    await close(call) { transaction throws(StoreError) in try Ledger.abandon(call, events: events, catalog: catalog, in: &transaction) }
  }

  private func close(_ call: ModelCallStart, _ body: @escaping @Sendable (inout WriteTransaction) throws(StoreError) -> [ModelCallEntry]) async {
    switch await uncancellable(body) {
    case .success(let entries):
      journal.recorded(entries)
    case .failure(let failure):
      TaskRouter.logger.error("Could not close a call; its cost stays pending call=\(call.id.uuidString, privacy: .private(mask: .hash)) code=\(failure.code, privacy: .public)")
    }
  }

  /// Runs apart from the caller's task, so a consumer that stops listening cannot cancel the write.
  private func uncancellable<T: Sendable>(_ body: @escaping @Sendable (inout WriteTransaction) throws(StoreError) -> T) async -> Result<T, StoreError> {
    let store = store
    return await Task { () async -> Result<T, StoreError> in
      do throws(StoreError) {
        return .success(try await store.write { transaction in try body(&transaction) })
      } catch {
        return .failure(error)
      }
    }.value
  }
}

/// Ledgers every stream: `begin` on the first iteration, the ids as soon as they arrive, `finish` after the outcome. A stream cancelled before
/// `finished` is left begun, so its cost stays pending until the provider confirms it, and the attempts it abandoned are written beneath it.
struct LedgeredProvider: ModelProvider {
  let base: any ModelProvider
  let ledger: CallLedger

  /// The stream counts as open from its first `next()`, before its task runs, so `RoutedCall.settled()` cannot pass a stream that is about to begin.
  /// The collector and the begin hook are those of the task that creates the stream.
  func stream(_ request: ModelRequest) -> ModelStream {
    let journals = [ledger.journal] + (CallJournal.collector.map { [$0] } ?? [])
    let hook = ModelCallHooks.begin
    let observer = ModelCallHooks.output
    let opened: @Sendable () -> Void = { for journal in journals { journal.opened() } }
    return ModelStream(onStart: opened) { continuation throws(ModelError) in
      defer { for journal in journals { journal.closed() } }
      guard request.model == ledger.route.model else { throw .invalidRequest("The request names a model other than its route's.") }
      let call = ledger.start()
      do throws(StoreError) {
        try await ledger.begin(call, hook: hook)
      } catch {
        if Task.isCancelled { throw .cancelled }
        TaskRouter.logger.error("Did not send a call the ledger could not record code=\(error.code, privacy: .public)")
        throw .notRecorded
      }
      for journal in journals.dropFirst() { journal.began(call.id) }
      var events: [ModelEvent] = []
      var isIdentified = false
      var progress = OutputProgress(observer, call: call.id)
      progress.begin(maxOutputTokens: request.maxOutputTokens)
      do throws(ModelError) {
        for try await event in base.stream(request) {
          Self.append(event, to: &events)
          switch event {
          case .textDelta(let text):
            progress.add(text)
          case .retrying:
            progress.end(.failed)
            progress.begin(maxOutputTokens: request.maxOutputTokens)
          case .finished(let usage, _, _):
            progress.end(.completed, reported: usage.output > 0 ? usage.output : nil)
          case .started:
            break
          }
          try continuation.yield(event)
          guard !isIdentified, case .started(let requestID, let generationID) = event, requestID != nil || generationID != nil else { continue }
          isIdentified = true
          await ledger.identify(call, requestID: requestID, generationID: generationID)
        }
      } catch {
        progress.end(error == .cancelled || Task.isCancelled ? .cancelled : .failed)
        let hasFinished = events.contains { if case .finished = $0 { true } else { false } }
        guard hasFinished || (error != .cancelled && !Task.isCancelled) else {
          TaskRouter.logger.notice("A call was cancelled before it finished; its cost stays pending call=\(call.id.uuidString, privacy: .private(mask: .hash))")
          await ledger.abandon(call, events: events)
          throw error
        }
        await ledger.finish(call, events: events, endedWith: error)
        throw error
      }
      progress.end(.failed)
      await ledger.finish(call, events: events, endedWith: nil)
    }
  }

  func validate(_ credential: ProviderCredential) async throws(ModelError) -> CredentialStatus {
    try await base.validate(credential)
  }

  func models() async throws(ModelError) -> [RemoteModel] {
    try await base.models()
  }

  /// Accounting needs only whether text arrived, so consecutive deltas are kept as one empty delta rather than a second copy of the reply.
  private static func append(_ event: ModelEvent, to events: inout [ModelEvent]) {
    switch (event, events.last) {
    case (.textDelta, .textDelta?): return
    case (.textDelta, _): events.append(.textDelta(""))
    default: events.append(event)
    }
  }
}
