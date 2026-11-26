import Foundation

nonisolated enum SyncAccessibilityID {
  static let activityToggle = "memoir.sync.activity.toggle"
  static let activityFailure = "memoir.sync.activity.failure"
  static let activityBodyOff = "memoir.sync.activity.body-off"
  static let activityUnreadable = "memoir.sync.activity.unreadable"

  static let fixed: [String] = [
    activityToggle,
    activityFailure,
    activityBodyOff,
    activityUnreadable,
  ]
}
