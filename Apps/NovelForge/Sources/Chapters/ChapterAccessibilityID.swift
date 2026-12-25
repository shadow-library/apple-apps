import Foundation

nonisolated enum ChapterAccessibilityID {
  static let checksDone = "novelforge.chapters.checks.done"
  static let compareDone = "novelforge.chapters.compare.done"
  static let costsDone = "novelforge.chapters.costs.done"
  static let summarizeCancel = "novelforge.chapters.summarize.cancel"
  static let summarizeConfirm = "novelforge.chapters.summarize.confirm"
  static let amendCancel = "novelforge.chapters.amend.cancel"
  static let amendConfirm = "novelforge.chapters.amend.confirm"
  static let amendReplaceConfirm = "novelforge.chapters.amend.replace-confirm"
  static let amendReplaceCancel = "novelforge.chapters.amend.replace-cancel"
  static let finalizeCancel = "novelforge.chapters.finalize.cancel"
  static let finalizeConfirm = "novelforge.chapters.finalize.confirm"
  static let generationCancel = "novelforge.chapters.generation.cancel"
  static let generationConfirm = "novelforge.chapters.generation.confirm"
  static let generationAutoFix = "novelforge.chapters.generation.auto-fix"
  static let generationMaxFixes = "novelforge.chapters.generation.max-fixes"
  static let checksStopConfirm = "novelforge.chapters.checks.stop-confirm"
  static let checksStopKeep = "novelforge.chapters.checks.stop-keep"
  static let checksRun = "novelforge.chapters.checks.run"
  static let checksPace = "novelforge.chapters.checks.pace"
  static let checksKindBase = "novelforge.chapters.checks.kind"
  static let finalizeOpen = "novelforge.chapters.finalize.open"
  static let finalizeOpenUpdates = "novelforge.chapters.finalize.open-updates"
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

  static let generate = "novelforge.chapters.generation.generate"
  static let approve = "novelforge.chapters.finalize.approve"
  static let approved = "novelforge.chapters.finalize.approved"
  static let readerStartNext = "novelforge.chapters.reader.start-next"
  static let readerImportDraft = "novelforge.chapters.reader.import-draft"
  static let chapterComment = "novelforge.chapters.chapter.comment"
  static let chapterVersions = "novelforge.chapters.chapter.versions"
  static let chapterChecks = "novelforge.chapters.chapter.checks"
  static let chapterDetails = "novelforge.chapters.chapter.details"
  static let chapterSummary = "novelforge.chapters.chapter.summary"
  static let chapterAmend = "novelforge.chapters.chapter.amend"
  static let readerRetry = "novelforge.chapters.reader.retry"
  static let chapterImportDraft = "novelforge.chapters.chapter.import-draft"
  static let versionsCompare = "novelforge.chapters.versions.compare"
  static let editorKeepMine = "novelforge.chapters.editor.keep-mine"
  static let editorUseNewer = "novelforge.chapters.editor.use-newer"
  static let editorCopy = "novelforge.chapters.editor.copy"
  static let editorLeave = "novelforge.chapters.editor.leave"
  static let editorRetry = "novelforge.chapters.editor.retry"
  static let editorUndo = "novelforge.chapters.editor.undo"
  static let editorLeaveConfirm = "novelforge.chapters.editor.leave-confirm"
  static let editorLeaveStay = "novelforge.chapters.editor.leave-stay"
  static let editorPlaceImage = "novelforge.chapters.editor.place-image"
  static let editorInsertMenu = "novelforge.chapters.editor.insert"
  static let editorFormatBase = "novelforge.chapters.editor.format"
  static let editorInsertBase = "novelforge.chapters.editor.insert-block"
  static let compareOlder = "novelforge.chapters.compare.older"
  static let compareNewer = "novelforge.chapters.compare.newer"
  static let planDone = "novelforge.chapters.plan.done"
  static let chapterPlan = "novelforge.chapters.chapter.plan"
  static let chapterDeleteDraft = "novelforge.chapters.chapter.delete-draft"
  static let replaceConfirm = "novelforge.chapters.chapter.replace-confirm"
  static let replaceCancel = "novelforge.chapters.chapter.replace-cancel"
  static let deleteDraftConfirm = "novelforge.chapters.delete-draft.confirm"
  static let deleteDraftCancel = "novelforge.chapters.delete-draft.cancel"
  static let readerStartRow = "novelforge.chapters.reader.start-row"
  static let versionsRestoreConfirm = "novelforge.chapters.versions.restore-confirm"
  static let versionsRestoreCancel = "novelforge.chapters.versions.restore-cancel"
  static let generationNoPlan = "novelforge.chapters.generation.no-plan"
  static let generationPlan = "novelforge.chapters.generation.plan"
  static let chapterRowBase = "novelforge.chapters.reader.chapter"
  static let volumeRowBase = "novelforge.chapters.reader.volume"

  static func checksKind(_ kind: String) -> String { "\(checksKindBase).row.\(normalized(kind))" }

  static func editorFormat(_ format: String) -> String { "\(editorFormatBase).row.\(normalized(format))" }

  static func editorInsert(_ format: String) -> String { "\(editorInsertBase).row.\(normalized(format))" }

  static func chapterRow(_ chapter: Int) -> String { "\(chapterRowBase).row.\(chapter)" }

  static func deleteDraftRow(_ chapter: Int) -> String { "novelforge.chapters.reader.delete-draft.row.\(chapter)" }

  static func versionsCompareRow(_ revision: String) -> String { "novelforge.chapters.versions.compare.row.\(normalized(revision))" }

  static let versionsRestoreRowPrefix = "novelforge.chapters.versions.restore.row."

  static func versionsRestoreRow(_ revision: String) -> String { versionsRestoreRowPrefix + normalized(revision) }

  static func volumeRow(_ key: String) -> String { "\(volumeRowBase).row.\(normalized(key))" }

  static func normalized(_ key: String) -> String {
    let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
    let mapped = String(key.lowercased().map { allowed.contains($0) ? $0 : "-" })
    return mapped.isEmpty ? "empty" : mapped
  }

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
    amendReplaceConfirm,
    amendReplaceCancel,
    finalizeCancel,
    finalizeConfirm,
    generationCancel,
    generationConfirm,
    generationAutoFix,
    generationMaxFixes,
    checksStopConfirm,
    checksStopKeep,
    checksRun,
    checksPace,
    finalizeOpen,
    finalizeOpenUpdates,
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
    generate,
    approve,
    approved,
    readerStartNext,
    readerImportDraft,
    chapterComment,
    chapterVersions,
    chapterChecks,
    chapterDetails,
    chapterSummary,
    chapterAmend,
    readerRetry,
    chapterImportDraft,
    versionsCompare,
    editorKeepMine,
    editorUseNewer,
    editorCopy,
    editorLeave,
    editorRetry,
    editorUndo,
    editorLeaveConfirm,
    editorLeaveStay,
    editorPlaceImage,
    editorInsertMenu,
    compareOlder,
    compareNewer,
    planDone,
    chapterPlan,
    chapterDeleteDraft,
    replaceConfirm,
    replaceCancel,
    deleteDraftConfirm,
    deleteDraftCancel,
    readerStartRow,
    versionsRestoreConfirm,
    versionsRestoreCancel,
    generationNoPlan,
    generationPlan,
  ]

  /// A chapter has at most one job line per job kind and review kind, so the two name its row.
  static func jobLine(kind: String, review: String?) -> String {
    [kind, review].compactMap { $0 }.joined(separator: "-").replacing("_", with: "-")
  }

  static func jobLineAction(_ action: JobLineAction, line: String, on screen: JobLineScreen) -> String {
    "novelforge.chapters.\(screen.rawValue).\(action.rawValue).row.\(line)"
  }
}
