import Foundation

nonisolated enum ReceiptsAccessibilityID {
  static let formStatus = "memoir.receipts.form.status"
  static let formScan = "memoir.receipts.form.scan"
  static let formChoosePhoto = "memoir.receipts.form.choose-photo"
  static let formChooseFile = "memoir.receipts.form.choose-file"
  static let formPreparingCancel = "memoir.receipts.form.preparing-cancel"
  static let formRemove = "memoir.receipts.form.remove"
  static let formPhotoIssue = "memoir.receipts.form.photo-issue"
  static let formRemoveFailed = "memoir.receipts.form.remove-failed"
  static let formRead = "memoir.receipts.form.read"
  static let formReading = "memoir.receipts.form.reading"
  static let formReadIssue = "memoir.receipts.form.read-issue"
  static let formTryAgain = "memoir.receipts.form.try-again"

  static let suggestionEmpty = "memoir.receipts.suggestion.empty"
  static let suggestionAmount = "memoir.receipts.suggestion.amount"
  static let suggestionAmountUnreadable = "memoir.receipts.suggestion.amount-unreadable"
  static let suggestionAmountUnusableCurrency = "memoir.receipts.suggestion.amount-unusable-currency"
  static let suggestionAmountTooPrecise = "memoir.receipts.suggestion.amount-too-precise"
  static let suggestionAmountAboveMaximum = "memoir.receipts.suggestion.amount-above-maximum"
  static let suggestionMerchant = "memoir.receipts.suggestion.merchant"
  static let suggestionDate = "memoir.receipts.suggestion.date"
  static let suggestionCategory = "memoir.receipts.suggestion.category"
  static let suggestionDismiss = "memoir.receipts.suggestion.dismiss"
  static let suggestionUse = "memoir.receipts.suggestion.use"

  static let viewerOpen = "memoir.receipts.viewer.open"
  static let viewerDone = "memoir.receipts.viewer.done"
  static let viewerZoomOut = "memoir.receipts.viewer.zoom-out"
  static let viewerZoomIn = "memoir.receipts.viewer.zoom-in"
  static let viewerShare = "memoir.receipts.viewer.share"
  static let viewerImage = "memoir.receipts.viewer.image"
  static let viewerLoading = "memoir.receipts.viewer.loading"
  static let viewerTryAgain = "memoir.receipts.viewer.try-again"
  static let viewerMissing = "memoir.receipts.viewer.missing"
  static let viewerUnreadable = "memoir.receipts.viewer.unreadable"
  static let viewerCorrupt = "memoir.receipts.viewer.corrupt"
  static let viewerSyncOff = "memoir.receipts.viewer.sync-off"
  static let viewerSyncUnavailable = "memoir.receipts.viewer.sync-unavailable"
  static let viewerKeyUnavailable = "memoir.receipts.viewer.key-unavailable"
  static let viewerFailed = "memoir.receipts.viewer.failed"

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
