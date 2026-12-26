import Foundation

nonisolated enum StoryAccessibilityID {
  static let formCancel = "novelforge.story.form.cancel"
  static let formConfirm = "novelforge.story.form.confirm"
  static let formFailure = "novelforge.story.form.failure"

  static let goalMetConfirm = "novelforge.story.goal-met.confirm"
  static let goalMetCancel = "novelforge.story.goal-met.cancel"
  static let dropConfirm = "novelforge.story.drop.confirm"
  static let dropCancel = "novelforge.story.drop.cancel"
  static let actionRemove = "novelforge.story.actions.remove"

  static func restoreRow(_ item: String) -> String {
    "novelforge.story.removed.restore.row.\(String(item.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }))"
  }

  static let formAdvanced = "novelforge.story.form.advanced"
  static let formKey = "novelforge.story.form.key"

  static let fixed: [String] = [
    formAdvanced,
    formKey,
    formCancel,
    formConfirm,
    formFailure,
    goalMetConfirm,
    goalMetCancel,
    dropConfirm,
    dropCancel,
    actionRemove,
  ]
}
