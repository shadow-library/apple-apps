import Foundation

nonisolated enum HistoryAccessibilityID {
  static let done = "folio.history.versions.done"
  static let list = "folio.history.versions.list"
  static let save = "folio.history.versions.save"
  static let empty = "folio.history.versions.empty"
  static let gone = "folio.history.versions.gone"
  static let failed = "folio.history.versions.failed"
  static let tryAgain = "folio.history.versions.try-again"
  static let failureOK = "folio.history.versions.failure-ok"
  static let locked = "folio.history.versions.locked"

  static let showChanges = "folio.history.preview.show-changes"
  static let comparison = "folio.history.preview.comparison"
  static let restore = "folio.history.preview.restore"
  static let actions = "folio.history.preview.actions"
  static let same = "folio.history.preview.same"
  static let changes = "folio.history.preview.changes"
  static let missingFiles = "folio.history.preview.missing-files"
  static let skippedBlocks = "folio.history.preview.skipped-blocks"
  static let previewFailed = "folio.history.preview.failed"
  static let previewTryAgain = "folio.history.preview.try-again"

  static let menuRestore = "folio.history.version-menu.restore"
  static let menuCopy = "folio.history.version-menu.restore-copy"
  static let menuName = "folio.history.version-menu.name"
  static let menuDelete = "folio.history.version-menu.delete"

  static let nameField = "folio.history.name.field"
  static let nameConfirm = "folio.history.name.confirm"
  static let nameCancel = "folio.history.name.cancel"
  static let restoreConfirm = "folio.history.restore.confirm"
  static let restoreCancel = "folio.history.restore.cancel"
  static let deleteConfirm = "folio.history.delete.confirm"
  static let deleteCancel = "folio.history.delete.cancel"
  static let undoRestore = "folio.history.restore.undo"
  static let undoCopy = "folio.history.restore-copy.undo"

  static let conflictsDone = "folio.history.conflicts.done"
  static let conflictsList = "folio.history.conflicts.list"
  static let conflictsEmpty = "folio.history.conflicts.empty"
  static let conflictsFailed = "folio.history.conflicts.failed"
  static let conflictsTryAgain = "folio.history.conflicts.try-again"
  static let conflictsUndo = "folio.history.conflicts.undo"
  static let recovered = "folio.history.recovered.card"
  static let banner = "folio.history.conflict-banner.callout"
  static let bannerReview = "folio.history.conflict-banner.review"

  static func fold(_ key: String) -> String { "folio.history.preview.fold.row.\(key)" }

  static let fixed: [String] = [
    done, list, save, empty, gone, failed, tryAgain, failureOK, locked, showChanges, comparison, restore, actions, same, changes, missingFiles, skippedBlocks, previewFailed,
    previewTryAgain, menuRestore, menuCopy, menuName, menuDelete, nameField, nameConfirm, nameCancel, restoreConfirm, restoreCancel, deleteConfirm, deleteCancel, undoRestore,
    undoCopy, conflictsDone, conflictsList, conflictsEmpty, conflictsFailed, conflictsTryAgain, conflictsUndo, recovered, banner, bannerReview,
  ]
}
