import Foundation

nonisolated enum VaultAccessibilityID {
  static let failureTryAgain = "memoir.vault.failure.try-again"
  static let failureDetail = "memoir.vault.failure.detail"
  static let lockedTryAgain = "memoir.vault.locked.try-again"
  static let failureUnavailable = "memoir.vault.failure.unavailable"
  static let lockedUnavailable = "memoir.vault.locked.unavailable"

  static let fixed: [String] = [
    failureTryAgain,
    failureDetail,
    lockedTryAgain,
    failureUnavailable,
    lockedUnavailable,
  ]
}
