import Foundation

nonisolated enum StoryBibleAccessibilityID {
  static let entityFormCancel = "novelforge.story-bible.entity-form.cancel"
  static let entityFormConfirm = "novelforge.story-bible.entity-form.confirm"
  static let entityFormFailure = "novelforge.story-bible.entity-form.failure"
  static let entityFormKeyIssue = "novelforge.story-bible.entity-form.key-issue"
  static let entityEdit = "novelforge.story-bible.entity.edit"
  static let entityRemove = "novelforge.story-bible.entity.remove"
  static let entityRemoveConfirm = "novelforge.story-bible.entity.remove-confirm"
  static let pageFormCancel = "novelforge.story-bible.page-form.cancel"
  static let pageFormConfirm = "novelforge.story-bible.page-form.confirm"
  static let pageFormFailure = "novelforge.story-bible.page-form.failure"
  static let pageFormSlugIssue = "novelforge.story-bible.page-form.slug-issue"
  static let pageVersionsDone = "novelforge.story-bible.page-versions.done"
  static let toolbarNew = "novelforge.story-bible.toolbar.new"
  static let toolbarNewPage = "novelforge.story-bible.toolbar.new-page"
  static let toolbarNewEntity = "novelforge.story-bible.toolbar.new-entity"
  static let toolbarKind = "novelforge.story-bible.toolbar.kind"

  static func entryRow(_ key: String) -> String { "novelforge.story-bible.list.entry.row.\(ChapterAccessibilityID.normalized(key))" }

  static let listRemoveConfirm = "novelforge.story-bible.list.remove-confirm"
  static let listRemoveCancel = "novelforge.story-bible.list.remove-cancel"
  static let entityRemoveCancel = "novelforge.story-bible.entity.remove-cancel"
  static let pageRemove = "novelforge.story-bible.page.remove"
  static let pageRemoveConfirm = "novelforge.story-bible.page.remove-confirm"
  static let pageRemoveCancel = "novelforge.story-bible.page.remove-cancel"
  static let pageRestoreConfirm = "novelforge.story-bible.page-versions.restore-confirm"
  static let pageRestoreCancel = "novelforge.story-bible.page-versions.restore-cancel"

  static let pageFormAdvanced = "novelforge.story-bible.page-form.advanced"
  static let entityFormAdvanced = "novelforge.story-bible.entity-form.advanced"

  static let fixed: [String] = [
    pageFormAdvanced,
    entityFormAdvanced,
    entityFormCancel,
    entityFormConfirm,
    entityFormFailure,
    entityFormKeyIssue,
    entityEdit,
    entityRemove,
    entityRemoveConfirm,
    pageFormCancel,
    pageFormConfirm,
    pageFormFailure,
    pageFormSlugIssue,
    pageVersionsDone,
    toolbarNew,
    toolbarNewPage,
    toolbarNewEntity,
    toolbarKind,
    listRemoveConfirm,
    listRemoveCancel,
    entityRemoveCancel,
    pageRemove,
    pageRemoveConfirm,
    pageRemoveCancel,
    pageRestoreConfirm,
    pageRestoreCancel,
  ]
}
