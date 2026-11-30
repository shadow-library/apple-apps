import Foundation

nonisolated enum PendingAccessibilityID {
  /// Waiting on you lists the job lines of every chapter, so a row names its chapter and `ChapterAccessibilityID.jobLine`.
  static func jobLineAction(_ action: ChapterAccessibilityID.JobLineAction, line: String, chapter: Int) -> String {
    "novelforge.pending.waiting.\(action.rawValue).row.chapter-\(chapter)-\(line)"
  }
}
