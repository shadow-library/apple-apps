import Foundation

nonisolated enum ChapterAccessibilityID {
  static let checksDone = "novelforge.chapters.checks.done"
  static let compareDone = "novelforge.chapters.compare.done"
  static let costsDone = "novelforge.chapters.costs.done"
  static let summarizeCancel = "novelforge.chapters.summarize.cancel"
  static let summarizeConfirm = "novelforge.chapters.summarize.confirm"
  static let amendCancel = "novelforge.chapters.amend.cancel"
  static let amendConfirm = "novelforge.chapters.amend.confirm"
  static let finalizeCancel = "novelforge.chapters.finalize.cancel"
  static let finalizeConfirm = "novelforge.chapters.finalize.confirm"
  static let generationCancel = "novelforge.chapters.generation.cancel"
  static let generationConfirm = "novelforge.chapters.generation.confirm"
  static let checksStopConfirm = "novelforge.chapters.checks.stop-confirm"
  static let checksStopKeep = "novelforge.chapters.checks.stop-keep"
  static let finalizeReadAgain = "novelforge.chapters.finalize.read-again"
  static let finalizeWaitingRead = "novelforge.chapters.finalize.waiting-read"
  static let summarizeRun = "novelforge.chapters.summarize.run"
  static let readerEdit = "novelforge.chapters.reader.edit"
  static let readerAwaitingDraft = "novelforge.chapters.reader.awaiting-draft"
  static let editorTitle = "novelforge.chapters.editor.title"
  static let editorBody = "novelforge.chapters.editor.body"
  static let editorSave = "novelforge.chapters.editor.save"
  static let editorDone = "novelforge.chapters.editor.done"
  static let editorSaving = "novelforge.chapters.editor.saving"
  static let editorUnsaved = "novelforge.chapters.editor.unsaved"
  static let editorSaved = "novelforge.chapters.editor.saved"
  static let editorNotSaved = "novelforge.chapters.editor.not-saved"

  enum JobLineScreen: String {
    case strip
    case checks
    case finalize
    case planStart = "plan-start"
  }

  enum JobLineAction: String {
    case cancel
    case runHere = "run-here"
    case resume
    case allow
    case tryAgain = "try-again"
    case readAgain = "read-again"
  }

  static let fixed: [String] = [
    checksDone,
    compareDone,
    costsDone,
    summarizeCancel,
    summarizeConfirm,
    amendCancel,
    amendConfirm,
    finalizeCancel,
    finalizeConfirm,
    generationCancel,
    generationConfirm,
    checksStopConfirm,
    checksStopKeep,
    finalizeReadAgain,
    finalizeWaitingRead,
    summarizeRun,
    readerEdit,
    readerAwaitingDraft,
    editorTitle,
    editorBody,
    editorSave,
    editorDone,
    editorSaving,
    editorUnsaved,
    editorSaved,
    editorNotSaved,
  ]

  /// A chapter has at most one job line per job kind and review kind, so the two name its row.
  static func jobLine(kind: String, review: String?) -> String {
    [kind, review].compactMap { $0 }.joined(separator: "-").replacing("_", with: "-")
  }

  static func jobLineAction(_ action: JobLineAction, line: String, on screen: JobLineScreen) -> String {
    "novelforge.chapters.\(screen.rawValue).\(action.rawValue).row.\(line)"
  }
}
