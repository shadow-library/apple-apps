import Foundation

nonisolated enum LibraryAccessibilityID {
  enum ActionPlacement: String {
    case toolbar
    case contextMenu = "context-menu"
  }

  enum NovelAction: String, CaseIterable {
    case edit
    case clone
    case archive
    case restore
  }

  static let novelFormCancel = "novelforge.library.novel-form.cancel"
  static let novelFormConfirm = "novelforge.library.novel-form.confirm"
  static let novelFormTitle = "novelforge.library.novel-form.title"
  static let novelFormTitleIssue = "novelforge.library.novel-form.title-issue"
  static let novelFormNotes = "novelforge.library.novel-form.notes"
  static let novelFormNotesIssue = "novelforge.library.novel-form.notes-issue"
  static let novelFormNotesFailure = "novelforge.library.novel-form.notes-failure"
  static let novelFormFailure = "novelforge.library.novel-form.failure"
  static let sidebarNewNovel = "novelforge.library.sidebar.new-novel"
  static let sidebarRetry = "novelforge.library.sidebar.retry"
  static let emptyNewNovel = "novelforge.library.empty.new-novel"
  static let welcomeStart = "novelforge.library.welcome.start"
  static let welcomeConnect = "novelforge.library.welcome.connect"
  static let welcomeTryDemo = "novelforge.library.welcome.try-demo"
  static let welcomeNotNow = "novelforge.library.welcome.not-now"
  static let overviewRestore = "novelforge.library.overview.restore"
  static let overviewRetry = "novelforge.library.overview.retry"
  static let vaultFailureUnavailable = "novelforge.library.vault-failure.unavailable"
  static let vaultFailureDetail = "novelforge.library.vault-failure.detail"
  static let vaultFailureTryAgain = "novelforge.library.vault-failure.try-again"
  static let vaultLockedUnavailable = "novelforge.library.vault-locked.unavailable"
  static let vaultLockedTryAgain = "novelforge.library.vault-locked.try-again"

  static let novelRowBase = "novelforge.library.sidebar.novel"

  static func novelRow(_ novel: UUID) -> String { "\(novelRowBase).row.\(novel.uuidString.lowercased())" }

  static func action(_ action: NovelAction, in placement: ActionPlacement) -> String { "novelforge.library.\(placement.rawValue).\(action.rawValue)" }

  static let fixed: [String] =
    [
      novelFormCancel,
      novelFormConfirm,
      novelFormTitle,
      novelFormTitleIssue,
      novelFormNotes,
      novelFormNotesIssue,
      novelFormNotesFailure,
      novelFormFailure,
      sidebarNewNovel,
      sidebarRetry,
      emptyNewNovel,
      welcomeStart,
      welcomeConnect,
      welcomeTryDemo,
      welcomeNotNow,
      overviewRestore,
      overviewRetry,
      vaultFailureUnavailable,
      vaultFailureDetail,
      vaultFailureTryAgain,
      vaultLockedUnavailable,
      vaultLockedTryAgain,
    ]
    + NovelAction.allCases.flatMap { action in [ActionPlacement.toolbar, .contextMenu].map { Self.action(action, in: $0) } }
}
