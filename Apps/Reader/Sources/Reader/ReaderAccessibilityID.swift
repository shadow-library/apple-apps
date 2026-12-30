import Foundation

nonisolated enum ReaderAccessibilityID {
  static let screen = "reader.reader.screen.root"
  static let loading = "reader.reader.screen.loading"
  static let failed = "reader.reader.screen.failed"
  static let retry = "reader.reader.screen.retry"
  static let notOnDevice = "reader.reader.screen.not-on-device"
  static let empty = "reader.reader.screen.empty"
  static let closeUnavailable = "reader.reader.screen.close"
  static let alertOK = "reader.reader.alert.ok"

  static let page = "reader.reader.page.text"
  static let pageBase = "reader.reader.page.page"
  static let pageNumberBase = "reader.reader.page.number"
  static let pageLoading = "reader.reader.page.loading"
  static let chapterFailed = "reader.reader.page.chapter-failed"
  static let chapterRetry = "reader.reader.page.chapter-retry"
  static let nextChapterEnd = "reader.reader.page.next-chapter"
  static let tapZoneHint = "reader.reader.page.tap-zone-hint"

  static let close = "reader.reader.chrome.close"
  static let title = "reader.reader.chrome.title"
  static let contents = "reader.reader.chrome.contents"
  static let bookmarks = "reader.reader.chrome.bookmarks"
  static let wiki = "reader.reader.chrome.wiki"
  static let appearance = "reader.reader.chrome.appearance"
  static let previousChapter = "reader.reader.chrome.previous-chapter"
  static let nextChapter = "reader.reader.chrome.next-chapter"
  static let scrubber = "reader.reader.chrome.scrubber"
  static let place = "reader.reader.chrome.place"
  static let mode = "reader.reader.chrome.mode"

  static let appearanceDone = "reader.reader.appearance.done"
  static let appearanceCancel = "reader.reader.appearance.cancel"
  static let appearanceSmaller = "reader.reader.appearance.smaller"
  static let appearanceLarger = "reader.reader.appearance.larger"
  static let appearanceSize = "reader.reader.appearance.size"
  static let appearanceTypeface = "reader.reader.appearance.typeface"
  static let appearanceLineHeight = "reader.reader.appearance.line-height"
  static let appearanceParagraphSpacing = "reader.reader.appearance.paragraph-spacing"
  static let appearanceMargins = "reader.reader.appearance.margins"
  static let appearanceAlignment = "reader.reader.appearance.alignment"
  static let appearanceHyphenation = "reader.reader.appearance.hyphenation"
  static let appearanceIndent = "reader.reader.appearance.indent"
  static let appearanceMode = "reader.reader.appearance.mode"
  static let appearanceTapZones = "reader.reader.appearance.tap-zones"
  static let appearanceDimming = "reader.reader.appearance.dimming"
  static let appearanceScope = "reader.reader.appearance.scope"
  static let appearanceAskOtherDevices = "reader.reader.appearance.ask-other-devices"

  static let contentsClose = "reader.reader.contents.close"
  static let zoomImage = "reader.reader.zoom.image"
  static let zoomClose = "reader.reader.zoom.close"
  static let zoomSave = "reader.reader.zoom.save"
  static let footnoteText = "reader.reader.footnote.text"
  static let footnoteClose = "reader.reader.footnote.close"

  static let wikiDone = "reader.reader.wiki.done"
  static let bookmarksDone = "reader.reader.bookmarks.done"
  static let bookmarksAdd = "reader.reader.bookmarks.add"
  static let bookmarksEmpty = "reader.reader.bookmarks.empty"
  static let addBookmarkNote = "reader.reader.add-bookmark.note"
  static let addBookmarkSave = "reader.reader.add-bookmark.save"
  static let addBookmarkCancel = "reader.reader.add-bookmark.cancel"
  static let removeBookmarkConfirm = "reader.reader.remove-bookmark.confirm"
  static let removeBookmarkCancel = "reader.reader.remove-bookmark.cancel"

  static let conflictJump = "reader.reader.conflict.jump"
  static let conflictStay = "reader.reader.conflict.stay"
  static let linkOpen = "reader.reader.link.open"
  static let linkCancel = "reader.reader.link.cancel"
  static let finishMark = "reader.reader.finish.mark-finished"
  static let finishNotNow = "reader.reader.finish.not-now"
  static let caughtUp = "reader.reader.finish.caught-up"
  static let caughtUpFollow = "reader.reader.finish.follow"

  static let modeOptionBase = "reader.reader.chrome.mode-option"
  static let themeBase = "reader.reader.appearance.theme"
  static let presetBase = "reader.reader.appearance.preset"
  static let chapterRowBase = "reader.reader.contents.chapter"
  static let bookmarkRowBase = "reader.reader.bookmarks.bookmark"
  static let removeBookmarkBase = "reader.reader.bookmarks.remove"

  static func modeOption(_ mode: String) -> String { "\(modeOptionBase).row.\(mode)" }
  static func theme(_ theme: String) -> String { "\(themeBase).row.\(RowKey.make(theme))" }
  static func preset(_ preset: String) -> String { "\(presetBase).row.\(RowKey.make(preset))" }
  static func chapterRow(_ chapter: String) -> String { "\(chapterRowBase).row.\(RowKey.make(chapter))" }
  static func page(_ index: Int) -> String { "\(pageBase).row.\(index + 1)" }
  static func pageNumber(_ index: Int) -> String { "\(pageNumberBase).row.\(index + 1)" }
  static func bookmarkRow(_ bookmark: UUID) -> String { "\(bookmarkRowBase).row.\(RowKey.make(bookmark))" }
  static func removeBookmarkRow(_ bookmark: UUID) -> String { "\(removeBookmarkBase).row.\(RowKey.make(bookmark))" }

  static let fixed: [String] = [
    screen,
    loading,
    failed,
    retry,
    notOnDevice,
    empty,
    closeUnavailable,
    alertOK,
    page,
    pageLoading,
    chapterFailed,
    chapterRetry,
    nextChapterEnd,
    tapZoneHint,
    close,
    title,
    contents,
    bookmarks,
    wiki,
    appearance,
    previousChapter,
    nextChapter,
    scrubber,
    place,
    mode,
    appearanceDone,
    appearanceCancel,
    appearanceSmaller,
    appearanceLarger,
    appearanceSize,
    appearanceTypeface,
    appearanceLineHeight,
    appearanceParagraphSpacing,
    appearanceMargins,
    appearanceAlignment,
    appearanceHyphenation,
    appearanceIndent,
    appearanceMode,
    appearanceTapZones,
    appearanceDimming,
    appearanceScope,
    appearanceAskOtherDevices,
    contentsClose,
    zoomImage,
    zoomClose,
    zoomSave,
    footnoteText,
    footnoteClose,
    wikiDone,
    bookmarksDone,
    bookmarksAdd,
    bookmarksEmpty,
    addBookmarkNote,
    addBookmarkSave,
    addBookmarkCancel,
    removeBookmarkConfirm,
    removeBookmarkCancel,
    conflictJump,
    conflictStay,
    linkOpen,
    linkCancel,
    finishMark,
    finishNotNow,
    caughtUp,
    caughtUpFollow,
  ]
}
