import Foundation

nonisolated enum ReceiptsAccessibilityID {
  static let formStatus = "accrue.receipts.form.status"
  static let formScan = "accrue.receipts.form.scan"
  static let formChoosePhoto = "accrue.receipts.form.choose-photo"
  static let formChooseFile = "accrue.receipts.form.choose-file"
  static let formPreparingCancel = "accrue.receipts.form.preparing-cancel"
  static let formRemove = "accrue.receipts.form.remove"
  static let formPhotoIssue = "accrue.receipts.form.photo-issue"
  static let formRemoveFailed = "accrue.receipts.form.remove-failed"
  static let formRead = "accrue.receipts.form.read"
  static let formReading = "accrue.receipts.form.reading"
  static let formReadIssue = "accrue.receipts.form.read-issue"
  static let formTryAgain = "accrue.receipts.form.try-again"

  static let suggestionEmpty = "accrue.receipts.suggestion.empty"
  static let suggestionAmount = "accrue.receipts.suggestion.amount"
  static let suggestionAmountUnreadable = "accrue.receipts.suggestion.amount-unreadable"
  static let suggestionAmountUnusableCurrency = "accrue.receipts.suggestion.amount-unusable-currency"
  static let suggestionAmountTooPrecise = "accrue.receipts.suggestion.amount-too-precise"
  static let suggestionAmountAboveMaximum = "accrue.receipts.suggestion.amount-above-maximum"
  static let suggestionMerchant = "accrue.receipts.suggestion.merchant"
  static let suggestionDate = "accrue.receipts.suggestion.date"
  static let suggestionCategory = "accrue.receipts.suggestion.category"
  static let suggestionDismiss = "accrue.receipts.suggestion.dismiss"
  static let suggestionUse = "accrue.receipts.suggestion.use"

  static let viewerOpen = "accrue.receipts.viewer.open"
  static let viewerDone = "accrue.receipts.viewer.done"
  static let viewerZoomOut = "accrue.receipts.viewer.zoom-out"
  static let viewerZoomIn = "accrue.receipts.viewer.zoom-in"
  static let viewerShare = "accrue.receipts.viewer.share"
  static let viewerImage = "accrue.receipts.viewer.image"
  static let viewerLoading = "accrue.receipts.viewer.loading"
  static let viewerTryAgain = "accrue.receipts.viewer.try-again"
  static let viewerMissing = "accrue.receipts.viewer.missing"
  static let viewerUnreadable = "accrue.receipts.viewer.unreadable"
  static let viewerCorrupt = "accrue.receipts.viewer.corrupt"
  static let viewerSyncOff = "accrue.receipts.viewer.sync-off"
  static let viewerSyncUnavailable = "accrue.receipts.viewer.sync-unavailable"
  static let viewerKeyUnavailable = "accrue.receipts.viewer.key-unavailable"
  static let viewerFailed = "accrue.receipts.viewer.failed"

  static let fixed: [String] = [
    formStatus,
    formScan,
    formChoosePhoto,
    formChooseFile,
    formPreparingCancel,
    formRemove,
    formPhotoIssue,
    formRemoveFailed,
    formRead,
    formReading,
    formReadIssue,
    formTryAgain,
    suggestionEmpty,
    suggestionAmount,
    suggestionAmountUnreadable,
    suggestionAmountUnusableCurrency,
    suggestionAmountTooPrecise,
    suggestionAmountAboveMaximum,
    suggestionMerchant,
    suggestionDate,
    suggestionCategory,
    suggestionDismiss,
    suggestionUse,
    viewerOpen,
    viewerDone,
    viewerZoomOut,
    viewerZoomIn,
    viewerShare,
    viewerImage,
    viewerLoading,
    viewerTryAgain,
    viewerMissing,
    viewerUnreadable,
    viewerCorrupt,
    viewerSyncOff,
    viewerSyncUnavailable,
    viewerKeyUnavailable,
    viewerFailed,
  ]
}
