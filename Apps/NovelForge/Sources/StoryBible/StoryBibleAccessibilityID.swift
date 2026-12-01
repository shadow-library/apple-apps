import Foundation

nonisolated enum StoryBibleAccessibilityID {
  static let entityFormCancel = "novelforge.story-bible.entity-form.cancel"
  static let entityFormConfirm = "novelforge.story-bible.entity-form.confirm"
  static let entityFormFailure = "novelforge.story-bible.entity-form.failure"
  static let entityFormKeyIssue = "novelforge.story-bible.entity-form.key-issue"
  static let pageFormCancel = "novelforge.story-bible.page-form.cancel"
  static let pageFormConfirm = "novelforge.story-bible.page-form.confirm"
  static let pageFormFailure = "novelforge.story-bible.page-form.failure"
  static let pageFormSlugIssue = "novelforge.story-bible.page-form.slug-issue"
  static let pageVersionsDone = "novelforge.story-bible.page-versions.done"
  static let toolbarNew = "novelforge.story-bible.toolbar.new"
  static let toolbarNewPage = "novelforge.story-bible.toolbar.new-page"
  static let toolbarNewEntity = "novelforge.story-bible.toolbar.new-entity"
  static let toolbarKind = "novelforge.story-bible.toolbar.kind"

  static let fixed: [String] = [
    entityFormCancel,
    entityFormConfirm,
    entityFormFailure,
    entityFormKeyIssue,
    pageFormCancel,
    pageFormConfirm,
    pageFormFailure,
    pageFormSlugIssue,
    pageVersionsDone,
    toolbarNew,
    toolbarNewPage,
    toolbarNewEntity,
    toolbarKind,
  ]
}
