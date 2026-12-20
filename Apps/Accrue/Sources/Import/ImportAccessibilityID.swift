import Foundation

nonisolated enum ImportAccessibilityID {
  static let guideCopy = "accrue.import.guide.copy"
  static let guideShare = "accrue.import.guide.share"
  static let guideFailed = "accrue.import.guide.failed"
  static let fileChoose = "accrue.import.file.choose"
  static let fileReading = "accrue.import.file.reading"
  static let fileFailed = "accrue.import.file.failed"
  static let reviewName = "accrue.import.review.name"
  static let reviewNothing = "accrue.import.review.nothing"
  static let reviewDuplicates = "accrue.import.review.duplicates"
  static let reviewDeleted = "accrue.import.review.deleted"
  static let reviewAlreadyImported = "accrue.import.review.already-imported"
  static let reviewWithoutBudget = "accrue.import.review.without-budget"
  static let reviewClosed = "accrue.import.review.closed"
  static let reviewUncategorized = "accrue.import.review.uncategorized"
  static let reviewProblems = "accrue.import.review.problems"
  static let reviewCopyProblems = "accrue.import.review.copy-problems"
  static let reviewImport = "accrue.import.review.import"
  static let reviewAnotherFile = "accrue.import.review.another-file"
  static let reviewFailed = "accrue.import.review.failed"
  static let doneSummary = "accrue.import.done.summary"
  static let doneViewExpenses = "accrue.import.done.view-expenses"
  static let doneAnotherFile = "accrue.import.done.another-file"
  static let doneUndo = "accrue.import.done.undo"
  static let doneUndoConfirm = "accrue.import.done.undo-confirm"
  static let doneUndoCancel = "accrue.import.done.undo-cancel"
  static let doneUndone = "accrue.import.done.undone"

  static func reviewTotal(_ code: String) -> String { "accrue.import.review.total.row.\(SharedAccessibilityID.slug(code))" }
  static func reviewBudget(_ code: String) -> String { "accrue.import.review.budget.row.\(SharedAccessibilityID.slug(code))" }

  static let fixed: [String] = [
    guideCopy,
    guideShare,
    guideFailed,
    fileChoose,
    fileReading,
    fileFailed,
    reviewName,
    reviewNothing,
    reviewDuplicates,
    reviewDeleted,
    reviewAlreadyImported,
    reviewWithoutBudget,
    reviewClosed,
    reviewUncategorized,
    reviewProblems,
    reviewCopyProblems,
    reviewImport,
    reviewAnotherFile,
    reviewFailed,
    doneSummary,
    doneViewExpenses,
    doneAnotherFile,
    doneUndo,
    doneUndoConfirm,
    doneUndoCancel,
    doneUndone,
  ]
}
