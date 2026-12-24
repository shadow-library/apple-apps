import Foundation

#if canImport(UIKit)
  import UIKit
#endif

/// Keeps the device from going to sleep while something long runs, and gives it some time after the app has left the screen.
struct WakeHold {
  /// Begins to hold and gives what ends it.
  let begin: @MainActor () -> @MainActor () -> Void

  func during<Value>(_ work: () async throws -> Value) async rethrows -> Value {
    let end = begin()
    defer { end() }
    return try await work()
  }

  static let none = WakeHold { {} }

  #if canImport(UIKit)
    static let system = WakeHold {
      let hold = ScreenHold()
      return { hold.end() }
    }
  #else
    static let system = WakeHold {
      let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Shadow Folio imports files")
      return { ProcessInfo.processInfo.endActivity(activity) }
    }
  #endif
}

#if canImport(UIKit)
  private final class ScreenHold {
    /// Two windows can each be at work.
    private static var count = 0 {
      didSet { UIApplication.shared.isIdleTimerDisabled = count > 0 }
    }
    private var task = UIBackgroundTaskIdentifier.invalid
    private var isHeld = true

    init() {
      Self.count += 1
      task = UIApplication.shared.beginBackgroundTask(withName: "com.shadow.apps.folio.import") { [weak self] in self?.endTask() }
    }

    func end() {
      guard isHeld else { return }
      isHeld = false
      Self.count -= 1
      endTask()
    }

    private func endTask() {
      guard task != .invalid else { return }
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
  }
#endif
