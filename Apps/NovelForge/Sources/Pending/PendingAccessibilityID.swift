import Foundation

nonisolated enum PendingAccessibilityID {
  static let openRowBase = "novelforge.pending.waiting.open"
  static let cardDone = "novelforge.pending.card.done"
  static let fixed: [String] = [cardDone]

  /// A row's summary, which opens where the item is settled, is named by the item's id.
  static func open(_ item: String) -> String { "\(openRowBase).row.\(ChapterAccessibilityID.normalized(item))" }

  static func reviewUpdates(chapter: Int) -> String { "novelforge.pending.waiting.review-updates.row.chapter-\(chapter)" }

  static func retryActions(_ proposal: UUID) -> String { "novelforge.pending.waiting.retry-actions.row.\(proposal.uuidString.lowercased())" }

  /// Waiting on you lists the job lines of every chapter, so a row names its chapter and `ChapterAccessibilityID.jobLine`.
  static func jobLineAction(_ action: ChapterAccessibilityID.JobLineAction, line: String, chapter: Int) -> String {
    "novelforge.pending.waiting.\(action.rawValue).row.chapter-\(chapter)-\(line)"
  }
}
