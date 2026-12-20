import Foundation

nonisolated enum DataAccessibilityID {
  static let settingsImport = "accrue.data.settings.import"
  static let settingsExport = "accrue.data.settings.export"
  static let settingsDelete = "accrue.data.settings.delete"
  static let exportPrepare = "accrue.data.export.prepare"
  static let exportTryAgain = "accrue.data.export.try-again"
  static let exportFailed = "accrue.data.export.failed"
  static let exportPreparing = "accrue.data.export.preparing"
  static let exportReady = "accrue.data.export.ready"
  static let exportSave = "accrue.data.export.save"
  static let exportShare = "accrue.data.export.share"
  static let exportClear = "accrue.data.export.clear"
  static let exportSaveFailure = "accrue.data.export.save-failure"
  static let exportMissingImages = "accrue.data.export.missing-images"
  static let deleteContinue = "accrue.data.delete.continue"
  static let deleteExportFirst = "accrue.data.delete.export-first"
  static let deleteTyped = "accrue.data.delete.typed"
  static let deleteConfirm = "accrue.data.delete.confirm"
  static let deleteStop = "accrue.data.delete.stop"
  static let deleteStopped = "accrue.data.delete.stopped"
  static let deleteFailure = "accrue.data.delete.failure"
  static let deleteDeleting = "accrue.data.delete.deleting"
  static let deleteDialogDelete = "accrue.data.delete.dialog-delete"
  static let deleteDialogKeep = "accrue.data.delete.dialog-keep"
  static let deleteStopDialogStop = "accrue.data.delete.stop-dialog-stop"
  static let deleteStopDialogKeepGoing = "accrue.data.delete.stop-dialog-keep-going"
  static let noticeOk = "accrue.data.notice.ok"
  static let restoreCancel = "accrue.data.restore.cancel"
  static let restoreConfirm = "accrue.data.restore.confirm"
  static let restoreRestoring = "accrue.data.restore.restoring"
  static let restoreFailed = "accrue.data.restore.failed"
  static let contentsFailed = "accrue.data.contents.failed"
  static let exportEncryptionNote = "accrue.data.export.encryption-note"
  static let restoreSyncNote = "accrue.data.restore.sync-note"

  static func deleteAcknowledge(_ key: String) -> String { "accrue.data.delete.acknowledge.row.\(SharedAccessibilityID.slug(key))" }
  static func contentsItem(_ key: String) -> String { "accrue.data.contents.item.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    settingsImport,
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
