import Foundation

#if os(iOS)
  import UIKit
#endif

/// How far a piece of work is, in the words its screen shows.
nonisolated struct TransferStep: Equatable, Sendable {
  let title: LocalizedStringResource
  /// Nil while nobody can tell how much there is to do.
  var fraction: Double?
}

@MainActor
enum TransferWork {
  /// Runs work that reports from any thread, as often as it likes: `show` hears only the newest report, a few times a second, and none once the work has ended.
  /// The device stays awake meanwhile.
  static func run<Report: Sendable, Value: Sendable>(
    showing show: @escaping @MainActor (Report) -> Void, work: @MainActor (_ report: @escaping @Sendable (Report) -> Void) async throws -> Value
  ) async throws -> Value {
    let (reports, continuation) = AsyncStream<Report>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let following = Task {
      for await report in reports {
        guard !Task.isCancelled else { return }
        show(report)
        guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
      }
    }
    DeviceAwake.begin()
    defer {
      DeviceAwake.end()
      following.cancel()
      continuation.finish()
    }
    return try await work { report in continuation.yield(report) }
  }
}

/// Keeps the device from sleeping while something is being read or written, and gives it the time the system allows after the owner left the app.
@MainActor
enum DeviceAwake {
  private static var holders = 0

  #if os(macOS)
    private static var activity: (any NSObjectProtocol)?
  #else
    private static var background = UIBackgroundTaskIdentifier.invalid
  #endif

  static func begin() {
    holders += 1
    guard holders == 1 else { return }
    #if os(macOS)
      activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Shadow Folio is reading or writing a file")
    #else
      UIApplication.shared.isIdleTimerDisabled = true
      background = UIApplication.shared.beginBackgroundTask(withName: "folio-transfer") { endBackground() }
    #endif
  }

  static func end() {
    holders -= 1
    guard holders == 0 else { return }
    #if os(macOS)
      if let activity { ProcessInfo.processInfo.endActivity(activity) }
      activity = nil
    #else
      UIApplication.shared.isIdleTimerDisabled = false
      endBackground()
    #endif
  }

  #if os(iOS)
    private static func endBackground() {
      guard background != .invalid else { return }
      UIApplication.shared.endBackgroundTask(background)
      background = .invalid
    }
  #endif
}
