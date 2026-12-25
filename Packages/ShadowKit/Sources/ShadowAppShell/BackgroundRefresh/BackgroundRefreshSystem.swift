import Foundation

/// Why the system refused a background refresh request (`BGTaskScheduler.Error`).
nonisolated enum BackgroundRefreshRefusal: Error, Equatable, Sendable {
  /// This device runs no background work, as on the Simulator or with Background App Refresh off.
  case unavailable
  /// The identifier or the background mode `fetch` is not in the Info.plist.
  case notPermitted
  case tooManyPending
  case unknown(code: Int)
}

/// A started `BGAppRefreshTask`.
protocol BackgroundRefreshTask: AnyObject {
  /// Called when the time is up. The system ends the app unless the task is completed soon after.
  func onExpiration(_ handler: @escaping @MainActor () -> Void)
  func complete(success: Bool)
}

/// `BGTaskScheduler` for app refreshes. The system decides when one starts, and whether.
protocol BackgroundRefreshScheduler: AnyObject {
  /// Only before the app has finished launching. A second registration of the same identifier replaces the handler.
  func register(_ identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void)
  /// Takes the place of a pending request for the same identifier.
  func submit(_ identifier: String, notBefore date: Date) async throws(BackgroundRefreshRefusal)
  func cancel(_ identifier: String)
}

/// The one refresh identifier `Project.app(capabilities: [.backgroundRefresh])` permits.
nonisolated enum BackgroundRefreshIdentifier {
  /// Nil in a build without the capability, where registering would be a programming error the system stops the app for.
  static func permitted(in infoDictionary: [String: Any]?) -> String? {
    guard let bundle = infoDictionary?["CFBundleIdentifier"] as? String, (infoDictionary?["UIBackgroundModes"] as? [String])?.contains("fetch") == true else { return nil }
    let identifier = "\(bundle).refresh"
    let permitted = infoDictionary?["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []
    return permitted.contains(identifier) ? identifier : nil
  }
}
