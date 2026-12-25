import Foundation
import OSLog
import ShadowCore

/// Asks iOS for a moment to sync now and then while the app is in the background, and ends each one exactly once: when `pass` is over, when its time is up or
/// when the system takes it back, whichever comes first.
@MainActor
final class SyncBackgroundRefresh {
  /// How long after the last look the next one is asked for. The system starts it when it sees fit, often hours later.
  static let interval: TimeInterval = 15 * 60
  /// The system gives a refresh about 30 seconds.
  static let deadline = Duration.seconds(25)
  private static let logger = Logger(category: "sync")

  private let identifier: String
  private let scheduler: any BackgroundRefreshScheduler
  private let deadline: Duration
  /// One look at the storage, and what puts the runtimes back when it was cut short.
  private let pass: @MainActor () async -> Void
  private let cutShort: @MainActor () async -> Void

  /// Registers with the system, so it has to be made before the app has finished launching.
  init(
    _ identifier: String, scheduler: any BackgroundRefreshScheduler, deadline: Duration = SyncBackgroundRefresh.deadline, pass: @escaping @MainActor () async -> Void,
    cutShort: @escaping @MainActor () async -> Void
  ) {
    self.identifier = identifier
    self.scheduler = scheduler
    self.deadline = deadline
    self.pass = pass
    self.cutShort = cutShort
    scheduler.register(identifier) { [weak self] task in
      guard let self else { return task.complete(success: false) }
      run(task)
    }
  }

  /// A refusal is no failure of the app's: with Background App Refresh turned off, or on the Simulator, sync waits for the app to be opened.
  func ask(at now: Date = Date()) async {
    do throws(BackgroundRefreshRefusal) {
      try await scheduler.submit(identifier, notBefore: now + Self.interval)
    } catch {
      Self.logger.info("No background refresh was scheduled reason=\(error.code, privacy: .public)")
    }
  }

  func withdraw() { scheduler.cancel(identifier) }

  private func run(_ task: any BackgroundRefreshTask) {
    let run = Run(task)
    run.work = Task {
      // First, since this one can be ended before it is over.
      await ask()
      guard !Task.isCancelled else { return }
      await pass()
      // Whoever cut it short ends it, once the runtimes are back in the background.
      guard !Task.isCancelled else { return }
      run.end(success: true)
    }
    run.limit = Task { [deadline] in
      guard (try? await Task.sleep(for: deadline)) != nil else { return }
      await run.cut(cutShort)
    }
    task.onExpiration { [cutShort] in Task { await run.cut(cutShort) } }
  }

  /// One refresh the system started.
  private final class Run {
    var work: Task<Void, Never>?
    var limit: Task<Void, Never>?
    private var task: (any BackgroundRefreshTask)?
    private var isCut = false

    init(_ task: any BackgroundRefreshTask) { self.task = task }

    func end(success: Bool) {
      limit?.cancel()
      task?.complete(success: success)
      task = nil
    }

    func cut(_ after: @escaping @MainActor () async -> Void) async {
      guard task != nil, !isCut else { return }
      isCut = true
      work?.cancel()
      // A request that is under way is not taken back, and the system waits for nobody.
      _ = await SyncBackgroundWork.bounded(.seconds(1), after)
      end(success: false)
    }
  }
}

extension BackgroundRefreshRefusal {
  var code: String {
    switch self {
    case .unavailable: "unavailable"
    case .notPermitted: "notPermitted"
    case .tooManyPending: "tooManyPending"
    case .unknown(let code): "unknown \(code)"
    }
  }
}
