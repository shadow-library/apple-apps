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

  static let exportProgress = "folio.transfer.export.progress"
  static let exportUnusable = "folio.transfer.export.unusable"
  static let exportLookAgain = "folio.transfer.export.look-again"
  static let exportDone = "folio.transfer.export.done"
  static let exportCancel = "folio.transfer.export.cancel"
  static let exportConfirm = "folio.transfer.export.confirm"
  static let exportFailed = "folio.transfer.export.failed"
  static let exportFormat = "folio.transfer.export.format"
  static let exportSummary = "folio.transfer.export.summary"
  static let exportSubpages = "folio.transfer.export.subpages"
  static let exportAttachments = "folio.transfer.export.attachments"
  static let exportProperties = "folio.transfer.export.properties"
  static let exportContents = "folio.transfer.export.contents"
  static let exportEveryRow = "folio.transfer.export.every-row"
  static let exportPaper = "folio.transfer.export.paper"
  static let exportOrientation = "folio.transfer.export.orientation"
  static let exportMargins = "folio.transfer.export.margins"
  static let exportValues = "folio.transfer.export.values"
  static let exportFormulas = "folio.transfer.export.formulas"
  static let exportDatabases = "folio.transfer.export.databases"
  static let exportReady = "folio.transfer.export.ready"
  static let exportSave = "folio.transfer.export.save"
  static let exportShare = "folio.transfer.export.share"
  static let exportSaveFailed = "folio.transfer.export.save-failed"
  static let exportPrint = "folio.transfer.export.print"
  static let exportPrintFailed = "folio.transfer.export.print-failed"
  static let exportPreview = "folio.transfer.export.preview"
  static let exportMissing = "folio.transfer.export.missing"
  static let exportNewer = "folio.transfer.export.newer"
  static let exportKept = "folio.transfer.export.kept"

  static let backupsBackUp = "folio.transfer.backups.back-up"
  static let backupsProgress = "folio.transfer.backups.progress"
  static let backupsFailed = "folio.transfer.backups.failed"
  static let backupsReady = "folio.transfer.backups.ready"
  static let backupsSave = "folio.transfer.backups.save"
  static let backupsShare = "folio.transfer.backups.share"
  static let backupsSaveFailed = "folio.transfer.backups.save-failed"
  static let backupsMissing = "folio.transfer.backups.missing"
  static let backupsNewer = "folio.transfer.backups.newer"
  static let backupsRestore = "folio.transfer.backups.restore"
  static let backupsAutomatic = "folio.transfer.backups.automatic"
  static let backupsDailyFailed = "folio.transfer.backups.daily-failed"
  static let backupsDailyTryAgain = "folio.transfer.backups.daily-try-again"
  static let backupsEmpty = "folio.transfer.backups.empty"
  static let backupsListFailed = "folio.transfer.backups.list-failed"
  static let backupsListTryAgain = "folio.transfer.backups.list-try-again"
  static let backupsDeleteConfirm = "folio.transfer.backups.delete-confirm"
  static let backupsDeleteCancel = "folio.transfer.backups.delete-cancel"
  static let backupsFailureOK = "folio.transfer.backups.failure-ok"

  static func backup(_ id: String) -> String { "folio.transfer.backups.backup.row.\(RowKey.make(id))" }
  static func backupMenu(_ id: String) -> String { "folio.transfer.backups.menu.row.\(RowKey.make(id))" }
  static func backupRestore(_ id: String) -> String { "folio.transfer.backups.restore-one.row.\(RowKey.make(id))" }
  static func backupShare(_ id: String) -> String { "folio.transfer.backups.share-one.row.\(RowKey.make(id))" }
  static func backupReveal(_ id: String) -> String { "folio.transfer.backups.reveal.row.\(RowKey.make(id))" }
  static func backupDelete(_ id: String) -> String { "folio.transfer.backups.delete.row.\(RowKey.make(id))" }
  static func backupSwipeDelete(_ id: String) -> String { "folio.transfer.backups.swipe-delete.row.\(RowKey.make(id))" }

  static let fixed: [String] = [
    progressCancel, restoreProgress, restoreUnusable, restoreCheckAgain, restoreFailed, restoreChanged, restoreDestination, restoreListed, restoreNewer,
    restoreMissing, restoreOutcome, restoreDone, restoreCancel, restoreConfirm, restoreOpen, contentsDate, backupsBackUp, backupsProgress, backupsFailed,
    backupsReady, backupsSave, backupsShare, backupsSaveFailed, backupsMissing, backupsNewer, backupsRestore, backupsAutomatic, backupsDailyFailed,
    backupsDailyTryAgain, backupsEmpty, backupsListFailed, backupsListTryAgain, backupsDeleteConfirm, backupsDeleteCancel, backupsFailureOK,
    exportProgress, exportUnusable, exportLookAgain, exportDone, exportCancel, exportConfirm, exportFailed, exportFormat, exportSummary, exportSubpages,
    exportAttachments, exportProperties, exportContents, exportEveryRow, exportPaper, exportOrientation, exportMargins, exportValues, exportFormulas,
    exportDatabases, exportReady, exportSave, exportShare, exportSaveFailed, exportPrint, exportPrintFailed, exportPreview, exportMissing, exportNewer,
    exportKept,
  ]
}
