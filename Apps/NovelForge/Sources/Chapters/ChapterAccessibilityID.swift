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
  ]
}
