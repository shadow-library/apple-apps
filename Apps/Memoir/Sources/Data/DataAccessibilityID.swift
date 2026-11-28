import Foundation

nonisolated enum DataAccessibilityID {
  static let settingsExport = "memoir.data.settings.export"
  static let settingsDelete = "memoir.data.settings.delete"
  static let exportPrepare = "memoir.data.export.prepare"
  static let exportTryAgain = "memoir.data.export.try-again"
  static let exportFailed = "memoir.data.export.failed"
  static let exportPreparing = "memoir.data.export.preparing"
  static let exportReady = "memoir.data.export.ready"
  static let exportSave = "memoir.data.export.save"
  static let exportShare = "memoir.data.export.share"
  static let exportClear = "memoir.data.export.clear"
  static let exportSaveFailure = "memoir.data.export.save-failure"
  static let exportMissingImages = "memoir.data.export.missing-images"
  static let deleteContinue = "memoir.data.delete.continue"
  static let deleteExportFirst = "memoir.data.delete.export-first"
  static let deleteTyped = "memoir.data.delete.typed"
  static let deleteConfirm = "memoir.data.delete.confirm"
  static let deleteStop = "memoir.data.delete.stop"
  static let deleteStopped = "memoir.data.delete.stopped"
  static let deleteFailure = "memoir.data.delete.failure"
  static let deleteDeleting = "memoir.data.delete.deleting"
  static let deleteDialogDelete = "memoir.data.delete.dialog-delete"
  static let deleteDialogKeep = "memoir.data.delete.dialog-keep"
  static let deleteStopDialogStop = "memoir.data.delete.stop-dialog-stop"
  static let deleteStopDialogKeepGoing = "memoir.data.delete.stop-dialog-keep-going"
  static let noticeOk = "memoir.data.notice.ok"
  static let restoreCancel = "memoir.data.restore.cancel"
  static let restoreConfirm = "memoir.data.restore.confirm"
  static let restoreRestoring = "memoir.data.restore.restoring"
  static let restoreFailed = "memoir.data.restore.failed"
  static let contentsFailed = "memoir.data.contents.failed"
  static let exportEncryptionNote = "memoir.data.export.encryption-note"
  static let restoreSyncNote = "memoir.data.restore.sync-note"

  static func deleteAcknowledge(_ key: String) -> String { "memoir.data.delete.acknowledge.row.\(SharedAccessibilityID.slug(key))" }
  static func contentsItem(_ key: String) -> String { "memoir.data.contents.item.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    settingsExport,
    settingsDelete,
    exportPrepare,
    exportTryAgain,
    exportFailed,
    exportPreparing,
    exportReady,
    exportSave,
    exportShare,
    exportClear,
    exportSaveFailure,
    exportMissingImages,
    deleteContinue,
    deleteExportFirst,
    deleteTyped,
    deleteConfirm,
    deleteStop,
    deleteStopped,
    deleteFailure,
    deleteDeleting,
    deleteDialogDelete,
    deleteDialogKeep,
    deleteStopDialogStop,
    deleteStopDialogKeepGoing,
    noticeOk,
    restoreCancel,
    restoreConfirm,
    restoreRestoring,
    restoreFailed,
    contentsFailed,
    exportEncryptionNote,
    restoreSyncNote,
  ]
}
