import Foundation

nonisolated enum TransferAccessibilityID {
  static let progressCancel = "folio.transfer.progress.cancel"

  static let restoreProgress = "folio.transfer.restore.progress"
  static let restoreUnusable = "folio.transfer.restore.unusable"
  static let restoreCheckAgain = "folio.transfer.restore.check-again"
  static let restoreFailed = "folio.transfer.restore.failed"
  static let restoreChanged = "folio.transfer.restore.changed"
  static let restoreDestination = "folio.transfer.restore.destination"
  static let restoreListed = "folio.transfer.restore.listed"
  static let restoreNewer = "folio.transfer.restore.newer"
  static let restoreMissing = "folio.transfer.restore.missing"
  static let restoreOutcome = "folio.transfer.restore.outcome"
  static let restoreDone = "folio.transfer.restore.done"
  static let restoreCancel = "folio.transfer.restore.cancel"
  static let restoreConfirm = "folio.transfer.restore.confirm"
  static let restoreOpen = "folio.transfer.restore.open"
  static let contentsDate = "folio.transfer.contents.date"

  static let fixed: [String] = [
    progressCancel, restoreProgress, restoreUnusable, restoreCheckAgain, restoreFailed, restoreChanged, restoreDestination, restoreListed, restoreNewer, restoreMissing,
    restoreOutcome, restoreDone, restoreCancel, restoreConfirm, restoreOpen, contentsDate,
  ]
}
