import Foundation

nonisolated enum WorkerAccessibilityID {
  static let notice = "novelforge.worker.devices.notice"
  static let loginItemApproval = "novelforge.worker.devices.login-item-approval"
  static let loginItemUnsigned = "novelforge.worker.devices.login-item-unsigned"
  static let loginItemRefused = "novelforge.worker.devices.login-item-refused"

  static let fixed: [String] = [
    notice,
    loginItemApproval,
    loginItemUnsigned,
    loginItemRefused,
  ]
}
