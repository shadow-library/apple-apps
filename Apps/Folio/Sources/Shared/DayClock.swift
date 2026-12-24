import FolioCore
import Foundation
import Observation

/// The day it is for the owner, for every screen that says "today" or works dates out from it. It turns at midnight in the device's zone, and when the zone or the
/// clock is set to something else.
@MainActor
@Observable
final class DayClock {
  private static let changes: [Notification.Name] = [.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange]

  private(set) var today: CivilDate
  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private var following: [Task<Void, Never>] = []
  @ObservationIgnored private var onTurn: (@MainActor () -> Void)?

  init(workspace: FolioWorkspace) {
    self.workspace = workspace
    today = workspace.moment().today
  }

  /// `onTurn` is called whenever a day has begun.
  func start(onTurn: @escaping @MainActor () -> Void) {
    guard following.isEmpty else { return }
    self.onTurn = onTurn
    refresh()
    following = Self.changes.map { name in
      Task { [weak self] in
        for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) { self?.refresh() }
      }
    }
  }

  func stop() {
    for task in following { task.cancel() }
    following = []
    onTurn = nil
  }

  /// A device that slept through midnight is told late, so coming back to the front asks as well.
  func refresh() {
    let day = workspace.moment().today
    guard day != today else { return }
    today = day
    onTurn?()
  }
}
