import Foundation

nonisolated enum ChatAccessibilityID {
  static let inspectorClose = "novelforge.chat.inspector.close"
  static let historyClose = "novelforge.chat.history.close"
  static let changesClose = "novelforge.chat.changes.close"
  static let revertCancel = "novelforge.chat.revert.cancel"
  static let revertConfirm = "novelforge.chat.revert.confirm"
  static let passageCommentCancel = "novelforge.chat.passage-comment.cancel"
  static let passageCommentConfirm = "novelforge.chat.passage-comment.confirm"
  static let composerMessage = "novelforge.chat.composer.message"
  static let composerSend = "novelforge.chat.composer.send"
  static let composerStop = "novelforge.chat.composer.stop"

  static let fixed: [String] = [
    inspectorClose,
    historyClose,
    changesClose,
    revertCancel,
    revertConfirm,
    passageCommentCancel,
    passageCommentConfirm,
    composerMessage,
    composerSend,
    composerStop,
  ]
}
