import Foundation

nonisolated enum StoryAccessibilityID {
  static let formCancel = "novelforge.story.form.cancel"
  static let formConfirm = "novelforge.story.form.confirm"
  static let formFailure = "novelforge.story.form.failure"

  static let fixed: [String] = [
    formCancel,
    formConfirm,
    formFailure,
  ]
}
