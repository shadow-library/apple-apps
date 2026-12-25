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
  static let composerPanel = "novelforge.chat.composer.panel"
  static let composerMode = "novelforge.chat.composer.mode"
  static let composerReplyOptions = "novelforge.chat.composer.reply-options"
  static let composerProseEdits = "novelforge.chat.composer.prose-edits"
  static let changesButton = "novelforge.chat.toolbar.changes"
  static let historyButton = "novelforge.chat.toolbar.history"
  static let newChatButton = "novelforge.chat.toolbar.new-chat"
  static let sessionActions = "novelforge.chat.toolbar.session-actions"
  static let changesEmpty = "novelforge.chat.changes.empty"
  static let trayPanel = "novelforge.chat.tray.panel"
  static let trayHide = "novelforge.chat.tray.hide"
  static let trayShow = "novelforge.chat.tray.show"
  static let planStartChip = "novelforge.chat.plan-start.chip"
  static let planStartMake = "novelforge.chat.plan-start.make"
  static let planStartNotNow = "novelforge.chat.plan-start.not-now"

  static func planStartCard(_ proposal: UUID) -> String { "novelforge.chat.plan-start.card.row.\(proposal.uuidString.lowercased())" }

  static let deleteConfirm = "novelforge.chat.delete.confirm"
  static let deleteCancel = "novelforge.chat.delete.cancel"
  static let discardConfirm = "novelforge.chat.discard.confirm"
  static let discardCancel = "novelforge.chat.discard.cancel"
  static let planDiscardConfirm = "novelforge.chat.plan-discard.confirm"
  static let planOpenChapter = "novelforge.chat.plan-card.open-chapter"
  static let planDiscardCancel = "novelforge.chat.plan-discard.cancel"

  static func trayOpenCard(_ proposal: UUID) -> String { "novelforge.chat.tray.open.row.\(proposal.uuidString.lowercased())" }

  static let composerOptions = "novelforge.chat.composer.options"

  static let fixed: [String] = [
    composerOptions,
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
    composerPanel,
    composerMode,
    composerReplyOptions,
    composerProseEdits,
    changesButton,
    historyButton,
    newChatButton,
    sessionActions,
    changesEmpty,
    trayPanel,
    trayHide,
    trayShow,
    planStartChip,
    planStartMake,
    planStartNotNow,
    deleteConfirm,
    deleteCancel,
    discardConfirm,
    discardCancel,
    planDiscardConfirm,
    planDiscardCancel,
    planOpenChapter,
  ]
}
