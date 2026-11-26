import Foundation

nonisolated enum VaultAccessibilityID {
  static let failureTryAgain = "memoir.vault.failure.try-again"
  static let failureDetail = "memoir.vault.failure.detail"
  static let lockedTryAgain = "memoir.vault.locked.try-again"

  static let fixed: [String] = [
    failureTryAgain,
    failureDetail,
    lockedTryAgain,
  ]
}
