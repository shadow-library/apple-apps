import Foundation

nonisolated enum ImportAccessibilityID {
  static let reviewConfirm = "reader.import.review.confirm"
  static let reviewCancel = "reader.import.review.cancel"
  static let reviewStatus = "reader.import.review.status"
  static let reviewNewCount = "reader.import.review.new-count"
  static let reviewRevisedCount = "reader.import.review.revised-count"
  static let reviewUnchangedCount = "reader.import.review.unchanged-count"
  static let reviewRemovedCount = "reader.import.review.removed-count"
  static let reviewChapterCount = "reader.import.review.chapter-count"
  static let reviewBytes = "reader.import.review.bytes"
  static let reviewNoChanges = "reader.import.review.no-changes"
  static let reviewNumberIdentity = "reader.import.review.number-identity"
  static let reviewApplying = "reader.import.review.applying"
  static let reading = "reader.import.reading.progress"
  static let failureOK = "reader.import.failure.ok"

  static let reviewWarningBase = "reader.import.review.warning"

  static func reviewWarning(_ index: Int) -> String { "\(reviewWarningBase).row.\(index)" }

  static let fixed: [String] = [
    reviewConfirm,
    reviewCancel,
    reviewStatus,
    reviewNewCount,
    reviewRevisedCount,
    reviewUnchangedCount,
    reviewRemovedCount,
    reviewChapterCount,
    reviewBytes,
    reviewNoChanges,
    reviewNumberIdentity,
    reviewApplying,
    reading,
    failureOK,
  ]
}
