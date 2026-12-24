import Foundation

nonisolated enum ImportAccessibilityID {
  static let chooseCancel = "folio.import.choose.cancel"
  static let chooseFiles = "folio.import.choose.files"
  static let chooseFolder = "folio.import.choose.folder"

  static let progress = "folio.import.progress.status"
  static let readCancel = "folio.import.progress.cancel"
  static let importStop = "folio.import.progress.stop"

  static let failed = "folio.import.failed.message"
  static let failedAgain = "folio.import.failed.try-again"
  static let failedOthers = "folio.import.failed.choose-others"
  static let failedCancel = "folio.import.failed.cancel"

  static let reviewCancel = "folio.import.review.cancel"
  static let reviewImport = "folio.import.review.import"
  static let reviewSummary = "folio.import.review.summary"
  static let reviewOthers = "folio.import.review.choose-others"
  static let reviewNothing = "folio.import.review.nothing"
  static let reviewNothingAdded = "folio.import.review.nothing-added"
  static let reviewSomeLeft = "folio.import.review.some-left"
  static let reviewFailure = "folio.import.review.failure"
  static let reviewWithoutBackup = "folio.import.review.without-backup"
  static let place = "folio.import.review.place"
  static let placeDone = "folio.import.review.place-done"
  static let folder = "folio.import.review.folder"
  static let folderTitle = "folio.import.review.folder-title"
  static let dayOrder = "folio.import.review.day-order"
  static let headerRow = "folio.import.review.header-row"

  static let copyList = "folio.import.findings.copy-list"
  static let missing = "folio.import.findings.missing"

  static let doneSummary = "folio.import.done.summary"
  static let doneOpen = "folio.import.done.open"
  static let doneClose = "folio.import.done.close"
  static let undo = "folio.import.done.undo"
  /// On the toast after Open, which offers to take the import back once its pages have been seen.
  static let toastTakeBack = "folio.import.done.toast-take-back"
  /// On the toast after that, which brings the pages back.
  static let toastUndo = "folio.import.done.toast-undo"

  /// A line of the pages that are going to be imported, by its place among them.
  static func outline(_ line: Int) -> String { "folio.import.review.page.row.\(line)" }

  static let dayOrderKeys = ["text", "month-first", "day-first"]
  static func dayOrderOption(_ order: String) -> String { "folio.import.review.day-order-option.row.\(order)" }

  static let fixed: [String] =
    [
      chooseCancel, chooseFiles, chooseFolder, progress, readCancel, importStop, failed, failedAgain, failedOthers, failedCancel, reviewCancel, reviewImport, reviewSummary,
      reviewOthers, reviewNothing, reviewNothingAdded, reviewSomeLeft, reviewFailure, reviewWithoutBackup, place, placeDone, folder, folderTitle, dayOrder, headerRow, copyList,
      missing,
      doneSummary, doneOpen, doneClose, undo, toastTakeBack, toastUndo,
    ] + dayOrderKeys.map(dayOrderOption)
}
