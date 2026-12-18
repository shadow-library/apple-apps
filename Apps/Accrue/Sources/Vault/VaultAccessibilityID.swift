import Foundation

nonisolated enum VaultAccessibilityID {
  static let failureTryAgain = "accrue.vault.failure.try-again"
  static let failureDetail = "accrue.vault.failure.detail"
  static let lockedTryAgain = "accrue.vault.locked.try-again"
  static let failureUnavailable = "accrue.vault.failure.unavailable"
  static let lockedUnavailable = "accrue.vault.locked.unavailable"

  static let fixed: [String] = [
    failureTryAgain,
    failureDetail,
    lockedTryAgain,
    failureUnavailable,
    lockedUnavailable,
  ]
}
