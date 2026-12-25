import Foundation

nonisolated enum SettingsAccessibilityID {
  static let windowSetUp = "folio.settings.window.set-up"
  static let windowOpen = "folio.settings.window.open"
  static let syncDone = "folio.settings.sync.done"
  static let generalName = "folio.settings.general.name"
  static let generalIcon = "folio.settings.general.icon"
  static let generalQuickNote = "folio.settings.general.quick-note"
  static let generalWeekStart = "folio.settings.general.week-start"
  static let generalAppearance = "folio.settings.general.appearance"
  static let generalFailure = "folio.settings.general.failure"
  static let generalTryAgain = "folio.settings.general.try-again"
  static let filesProgress = "folio.settings.files.progress"
  static let filesStop = "folio.settings.files.stop"
  static let filesComplete = "folio.settings.files.complete"
  static let filesMissing = "folio.settings.files.missing"
  static let filesDownload = "folio.settings.files.download"
  static let filesProblem = "folio.settings.files.problem"
  static let filesFailure = "folio.settings.files.failure"
  static let filesTryAgain = "folio.settings.files.try-again"
  static let dataImport = "folio.settings.data.import"
  static let dataExport = "folio.settings.data.export"
  static let dataTrash = "folio.settings.data.trash"
  static let dataTrashSooner = "folio.settings.data.trash-sooner"
  static let dataTrashCancel = "folio.settings.data.trash-cancel"
  static let dataVersions = "folio.settings.data.versions"
  static let dataUsageAttachments = "folio.settings.data.usage-attachments"
  static let dataUsageFailure = "folio.settings.data.usage-failure"
  static let dataUsageTryAgain = "folio.settings.data.usage-try-again"
  static let recoveryCheck = "folio.settings.recovery.check"
  static let recoveryHealthy = "folio.settings.recovery.healthy"
  static let recoveryFailure = "folio.settings.recovery.failure"
  static let recoveryTryAgain = "folio.settings.recovery.try-again"
  static let recoveryRepair = "folio.settings.recovery.repair"
  static let recoveryRepaired = "folio.settings.recovery.repaired"
  static let recoveryShow = "folio.settings.recovery.show"
  static let recoveryWait = "folio.settings.recovery.wait"
  static let recoveryRestore = "folio.settings.recovery.restore"
  static let recoveryPhrase = "folio.settings.recovery.phrase"
  static let scheduleEmpty = "folio.settings.schedule.empty"
  static let scheduleFailure = "folio.settings.schedule.failure"
  static let scheduleTryAgain = "folio.settings.schedule.try-again"
  static let scheduleLast = "folio.settings.schedule.last"
  static let scheduleProblem = "folio.settings.schedule.problem"
  static let scheduleRun = "folio.settings.schedule.run"
  static let deleteTerms = "folio.settings.delete.terms"
  static let deleteUnsent = "folio.settings.delete.unsent"
  static let deleteBackup = "folio.settings.delete.backup"
  static let deleteAgreeGone = "folio.settings.delete.agree-gone"
  static let deleteAgreeOthers = "folio.settings.delete.agree-others"
  static let deleteTyped = "folio.settings.delete.typed"
  static let deleteConfirm = "folio.settings.delete.confirm"
  static let deleteDialogDelete = "folio.settings.delete.dialog-delete"
  static let deleteDialogKeep = "folio.settings.delete.dialog-keep"
  static let deleteNoticeOK = "folio.settings.delete.notice-ok"

  /// The raw values of `SettingsPage`, of the Mac window's tabs, of `AppAppearance` and of `HealthFinding`, which flows cannot import.
  static let pageKeys = ["general", "sync", "data", "backups", "recovery", "schedule", "delete", "about"]
  static let tabKeys = ["general", "sync", "data", "recovery", "about"]
  static let appearanceKeys = ["system", "light", "dark"]
  static let findingKeys = ["lost", "unreadable", "unseen-blocks", "loose-blocks", "missing-files"]

  static func link(_ page: String) -> String { "folio.settings.list.row.\(page)" }
  static func tab(_ key: String) -> String { "folio.settings.window.row.\(key)" }
  static func appearanceOption(_ key: String) -> String { "folio.settings.general.row.\(key)" }
  static func finding(_ key: String) -> String { "folio.settings.recovery.row.\(key)" }
  static func schedule(_ template: String) -> String { "folio.settings.schedule.row.\(template)" }

  static let fixed: [String] =
    [
      windowSetUp, windowOpen, syncDone, generalName, generalIcon, generalQuickNote, generalWeekStart, generalAppearance, generalFailure, generalTryAgain, filesProgress, filesStop,
      filesComplete, filesMissing,
      filesDownload, filesProblem, filesFailure, filesTryAgain, dataImport, dataExport, dataTrash, dataTrashSooner, dataTrashCancel, dataVersions, dataUsageAttachments,
      dataUsageFailure, dataUsageTryAgain, recoveryCheck, recoveryHealthy, recoveryFailure, recoveryTryAgain, recoveryRepair, recoveryRepaired, recoveryShow, recoveryWait,
      recoveryRestore, recoveryPhrase, scheduleEmpty, scheduleFailure, scheduleTryAgain, scheduleLast, scheduleProblem, scheduleRun, deleteTerms, deleteUnsent, deleteBackup,
      deleteAgreeGone, deleteAgreeOthers, deleteTyped, deleteConfirm, deleteDialogDelete, deleteDialogKeep, deleteNoticeOK,
    ] + pageKeys.map(link) + tabKeys.map(tab) + appearanceKeys.map(appearanceOption) + findingKeys.map(finding)
}
