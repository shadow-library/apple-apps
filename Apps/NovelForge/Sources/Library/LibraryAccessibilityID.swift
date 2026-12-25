import Foundation

nonisolated enum LibraryAccessibilityID {
  enum ActionPlacement: String {
    case toolbar
    case contextMenu = "context-menu"
  }

  enum OverviewTile: String, CaseIterable {
    case chaptersFinal = "chapters-final"
    case drafted
    case approved
    case stale
    case nextChapter = "next-chapter"
    case activeVolume = "active-volume"
    case milestones
    case storyBible = "story-bible"
    case notebook
  }

  enum NovelAction: String, CaseIterable {
    case edit
    case clone
    case archive
    case restore
    case delete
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
  static let welcomeTitle = "novelforge.library.welcome.title"
  static let welcomeStart = "novelforge.library.welcome.start"
  static let welcomeConnect = "novelforge.library.welcome.connect"
  static let welcomeTryDemo = "novelforge.library.welcome.try-demo"
  static let welcomeContinue = "novelforge.library.welcome.continue"
  static let overviewRestore = "novelforge.library.overview.restore"
  static let overviewDelete = "novelforge.library.overview.delete"
  static let deleteNovelConfirm = "novelforge.library.delete-novel.confirm"
  static let deleteNovelCancel = "novelforge.library.delete-novel.cancel"
  static let overviewRetry = "novelforge.library.overview.retry"
  static let vaultFailureUnavailable = "novelforge.library.vault-failure.unavailable"
  static let vaultFailureDetail = "novelforge.library.vault-failure.detail"
  static let vaultFailureTryAgain = "novelforge.library.vault-failure.try-again"
  static let vaultLockedUnavailable = "novelforge.library.vault-locked.unavailable"
  static let vaultLockedTryAgain = "novelforge.library.vault-locked.try-again"
  static let checklistRetry = "novelforge.library.checklist.retry"
  static let checklistBringBack = "novelforge.library.checklist.bring-back"

  static let novelRowBase = "novelforge.library.sidebar.novel"
  static let checklistActionsBase = "novelforge.library.checklist.actions"

  static func novelRow(_ novel: UUID) -> String { "\(novelRowBase).row.\(novel.uuidString.lowercased())" }

  static func overviewTile(_ tile: OverviewTile) -> String { "novelforge.library.overview.\(tile.rawValue)" }

  /// A checklist row is named by its item's key, whose words are joined by `_`.
  static func checklistActions(_ key: String) -> String { "\(checklistActionsBase).row.\(key.replacing("_", with: "-"))" }

  static func action(_ action: NovelAction, in placement: ActionPlacement) -> String { "novelforge.library.\(placement.rawValue).\(action.rawValue)" }

  static let novelFormCopied = "novelforge.library.novel-form.copied"
  static let sidebarSettings = "novelforge.library.sidebar.settings"

  static let fixed: [String] =
    [
      novelFormCopied,
      sidebarSettings,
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
      welcomeTitle,
      welcomeStart,
      welcomeConnect,
      welcomeTryDemo,
      welcomeContinue,
      overviewRestore,
      overviewDelete,
      deleteNovelConfirm,
      deleteNovelCancel,
      overviewRetry,
      vaultFailureUnavailable,
      vaultFailureDetail,
      vaultFailureTryAgain,
      vaultLockedUnavailable,
      vaultLockedTryAgain,
      checklistRetry,
      checklistBringBack,
    ]
    + OverviewTile.allCases.map(overviewTile)
    + NovelAction.allCases.flatMap { action in [ActionPlacement.toolbar, .contextMenu].map { Self.action(action, in: $0) } }
}
