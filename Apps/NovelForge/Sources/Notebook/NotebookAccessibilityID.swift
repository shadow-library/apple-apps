import Foundation

nonisolated enum NotebookAccessibilityID {
  static let noteFormCancel = "novelforge.notebook.note-form.cancel"
  static let noteFormConfirm = "novelforge.notebook.note-form.confirm"
  static let withdrawCancel = "novelforge.notebook.withdraw.cancel"
  static let withdrawConfirm = "novelforge.notebook.withdraw.confirm"
  static let notesSaveFailure = "novelforge.notebook.notes.save-failure"

  static let fixed: [String] = [
    noteFormCancel,
    noteFormConfirm,
    withdrawCancel,
    withdrawConfirm,
    notesSaveFailure,
  ]
}
