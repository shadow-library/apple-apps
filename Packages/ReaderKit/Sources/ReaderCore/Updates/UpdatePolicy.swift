import Foundation

public enum UpdateSchedule: String, CaseIterable, Sendable {
  case manual
  case daily
}

/// What the device reports at the moment automatic work would start; the app reads it from the system, the policy only weighs it.
public struct DeviceConditions: Hashable, Sendable {
  public var isOnline: Bool
  public var isMetered: Bool
  public var isLowPower: Bool

  public init(isOnline: Bool = true, isMetered: Bool = false, isLowPower: Bool = false) {
    self.isOnline = isOnline
    self.isMetered = isMetered
    self.isLowPower = isLowPower
  }
}

/// The library's update settings with their defaults: checks once a day on Wi-Fi only, notifies about new chapters, and downloads nothing on its own.
public struct UpdatePolicy: Hashable, Sendable {
  public static let checkInterval: TimeInterval = 24 * 60 * 60
  public static let firstRetry: TimeInterval = 60 * 60
  public static let defaultAutomaticDownloadLimitBytes = 5 * 1_024 * 1_024

  public var schedule: UpdateSchedule
  public var checksOnWiFiOnly: Bool
  public var notifiesNewChapters: Bool
  public var downloadsAutomatically: Bool
  public var automaticDownloadLimitBytes: Int

  public init(
    schedule: UpdateSchedule = .daily, checksOnWiFiOnly: Bool = true, notifiesNewChapters: Bool = true, downloadsAutomatically: Bool = false,
    automaticDownloadLimitBytes: Int = UpdatePolicy.defaultAutomaticDownloadLimitBytes
  ) {
    self.schedule = schedule
    self.checksOnWiFiOnly = checksOnWiFiOnly
    self.notifiesNewChapters = notifiesNewChapters
    self.downloadsAutomatically = downloadsAutomatically
    self.automaticDownloadLimitBytes = max(0, automaticDownloadLimitBytes)
  }

  public init(settings: ReaderSettingsRecord?) {
    let defaults = UpdatePolicy()
    self.init(
      schedule: settings?.checksInBackground.map { $0 ? .daily : .manual } ?? defaults.schedule,
      checksOnWiFiOnly: settings?.checksOnWiFiOnly ?? defaults.checksOnWiFiOnly, notifiesNewChapters: settings?.notifiesNewChapters ?? defaults.notifiesNewChapters,
      downloadsAutomatically: settings?.downloadsAutomatically ?? defaults.downloadsAutomatically,
      automaticDownloadLimitBytes: settings?.automaticDownloadLimitBytes ?? defaults.automaticDownloadLimitBytes)
  }

  /// A clock that moved back past the last check makes a check due rather than holding it off until the clock catches up.
  public func shouldAutoCheck(now: Date, lastChecked: Date?) -> Bool {
    guard schedule == .daily else { return false }
    guard let lastChecked else { return true }
    let elapsed = now.timeIntervalSince(lastChecked)
    return elapsed < 0 || elapsed >= Self.checkInterval
  }

  /// A source that could not be reached is tried again after an hour, then twice as long after each further failure, at most a day.
  public static func retryAfter(failedAt: Date, consecutiveFailures: Int) -> Date {
    let doublings = min(max(0, consecutiveFailures - 1), 10)
    return failedAt.addingTimeInterval(min(firstRetry * Double(1 << doublings), checkInterval))
  }

  public func permitsAutomaticWork(_ conditions: DeviceConditions) -> Bool {
    conditions.isOnline && !conditions.isLowPower && !(checksOnWiFiOnly && conditions.isMetered)
  }

  public func shouldAutoCheck(now: Date, lastChecked: Date?, conditions: DeviceConditions) -> Bool {
    permitsAutomaticWork(conditions) && shouldAutoCheck(now: now, lastChecked: lastChecked)
  }

  /// Only an update of a novel being read, never a first download, and only within the size limit.
  public func shouldDownloadAutomatically(_ update: AvailableUpdate, isReading: Bool, conditions: DeviceConditions) -> Bool {
    downloadsAutomatically && isReading && !update.isFirstDownload && update.hasChanges && update.bytesToDownload <= automaticDownloadLimitBytes
      && permitsAutomaticWork(conditions)
  }
}
