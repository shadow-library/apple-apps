import Foundation
import Network
import OSLog
import ReaderCore
import Synchronization
import UserNotifications

/// Whether the network is up, and whether it costs: an expensive path (cellular, a personal hotspot) or a constrained one (Low Data Mode) counts as
/// metered, so "Wi-Fi only" holds off on both.
nonisolated final class NetworkConditions: DeviceConditionsProvider, Sendable {
  private let monitor = NWPathMonitor()
  private let latest = Mutex<NetworkState?>(nil)

  init() {
    monitor.pathUpdateHandler = { [weak self] path in self?.latest.withLock { $0 = NetworkState(path) } }
    monitor.start(queue: DispatchQueue(label: "com.shadow.apps.reader.network"))
  }

  deinit {
    monitor.cancel()
  }

  /// `currentPath` reads unsatisfied until the monitor's first update, so a check at launch waits for that update, briefly, rather than finding the device
  /// offline and skipping its run.
  func current() async -> DeviceConditions {
    let deadline = ContinuousClock.now + Self.firstUpdateWait
    while latest.withLock({ $0 }) == nil, ContinuousClock.now < deadline {
      do {
        try await Task.sleep(for: .milliseconds(50))
      } catch {
        break
      }
    }
    let network = latest.withLock { $0 } ?? NetworkState(monitor.currentPath)
    return network.conditions(isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
  }

  static let firstUpdateWait = Duration.seconds(2)
}

nonisolated struct NetworkState: Equatable, Sendable {
  let isOnline: Bool
  let isExpensive: Bool
  let isConstrained: Bool

  init(isOnline: Bool, isExpensive: Bool, isConstrained: Bool) {
    self.isOnline = isOnline
    self.isExpensive = isExpensive
    self.isConstrained = isConstrained
  }

  init(_ path: NWPath) {
    self.init(isOnline: path.status == .satisfied, isExpensive: path.isExpensive, isConstrained: path.isConstrained)
  }

  func conditions(isLowPower: Bool) -> DeviceConditions {
    DeviceConditions(isOnline: isOnline, isMetered: isExpensive || isConstrained, isLowPower: isLowPower)
  }
}

/// Local notifications only; nothing is pushed from a server. Authorization is asked only from Update settings, when the owner turns notifications on.
nonisolated struct LocalUpdateNotifier: UpdateNotifier {
  static let identifierPrefix = "com.shadow.apps.reader.update."
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "notifications")

  func permission() async -> NotificationPermission {
    switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
    case .notDetermined: .notAsked
    case .denied: .denied
    default: .granted
    }
  }

  func requestPermission() async -> NotificationPermission {
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    } catch {
      Self.log.error("notification authorization failed")
    }
    return await permission()
  }

  func notify(_ fresh: [AvailableUpdate]) async {
    guard await permission() == .granted else { return }
    let center = UNUserNotificationCenter.current()
    for update in fresh {
      let content = UNMutableNotificationContent()
      content.title = update.title
      content.body = Self.body(newChapters: update.newChapters.count)
      do {
        try await center.add(UNNotificationRequest(identifier: Self.identifierPrefix + update.novel.text, content: content, trigger: nil))
      } catch {
        Self.log.error("an update notification was not added")
      }
    }
  }

  static func body(newChapters: Int) -> String {
    guard newChapters > 0 else { return String(localized: "Revised chapters are ready to download.", table: "App") }
    return String(localized: "\(newChapters) new chapters are ready to download.", table: "App")
  }
}

/// The space left on the volume holding the downloads, for an update that would not fit; reading it is the DiskSpace required-reason API (E174.1).
nonisolated struct VolumeStorageSpace: StorageSpace {
  func availableBytes(at directory: URL) -> Int? {
    guard let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) else { return nil }
    return values.volumeAvailableCapacityForImportantUsage.flatMap { Int(exactly: $0) }
  }
}
