#if os(iOS)
  import BackgroundTasks
  import Foundation
  import OSLog
  import ShadowCore

  /// One per process: the system kills an app that registers the same identifier twice, so each reaches `BGTaskScheduler` once and a later registration
  /// only replaces the handler.
  final class SystemBackgroundRefreshScheduler: BackgroundRefreshScheduler {
    static let shared = SystemBackgroundRefreshScheduler()

    nonisolated private static let logger = Logger(category: "refresh")

    private var launches: [String: @MainActor (any BackgroundRefreshTask) -> Void] = [:]

    private init() {}

    func register(_ identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void) {
      let first = launches.updateValue(launch, forKey: identifier) == nil
      guard first else { return }
      let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
        MainActor.assumeIsolated { SystemBackgroundRefreshScheduler.shared.launched(task, as: identifier) }
      }
      if !registered { Self.logger.error("The background refresh identifier is not in the Info.plist") }
    }

    func submit(_ identifier: String, notBefore date: Date) async throws(BackgroundRefreshRefusal) {
      try await Self.send(identifier, notBefore: date)
    }

    func cancel(_ identifier: String) {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }

    private func launched(_ task: BGTask, as identifier: String) {
      guard let task = task as? BGAppRefreshTask, let launch = launches[identifier] else { return task.setTaskCompleted(success: false) }
      launch(SystemBackgroundRefreshTask(task))
    }

    /// `BGTaskScheduler` asks that submissions stay off the main thread.
    @concurrent
    nonisolated private static func send(_ identifier: String, notBefore date: Date) async throws(BackgroundRefreshRefusal) {
      let request = BGAppRefreshTaskRequest(identifier: identifier)
      request.earliestBeginDate = date
      do {
        if #available(iOS 27, *) {
          try await BGTaskScheduler.shared.submitTaskRequest(request)
        } else {
          try BGTaskScheduler.shared.submit(request)
        }
      } catch let error as BGTaskScheduler.Error {
        throw BackgroundRefreshRefusal(error.code)
      } catch {
        throw .unknown(code: (error as NSError).code)
      }
    }
  }

  final class SystemBackgroundRefreshTask: BackgroundRefreshTask {
    private let task: BGAppRefreshTask

    init(_ task: BGAppRefreshTask) {
      self.task = task
    }

    /// The system calls the handler on a queue of its own.
    func onExpiration(_ handler: @escaping @MainActor () -> Void) {
      task.expirationHandler = { @Sendable in Task { @MainActor in handler() } }
    }

    func complete(success: Bool) {
      task.setTaskCompleted(success: success)
    }
  }

  extension BackgroundRefreshRefusal {
    nonisolated init(_ code: BGTaskScheduler.Error.Code) {
      self =
        switch code {
        case .unavailable: .unavailable
        case .notPermitted: .notPermitted
        case .tooManyPendingTaskRequests: .tooManyPending
        default: .unknown(code: code.rawValue)
        }
    }
  }
#endif
