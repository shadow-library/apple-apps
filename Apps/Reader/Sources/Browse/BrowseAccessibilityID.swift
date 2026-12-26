import Foundation

nonisolated enum BrowseAccessibilityID {
  static let addCatalog = "reader.browse.home.add-catalog"
  static let refresh = "reader.browse.home.refresh"
  static let allSources = "reader.browse.home.all-sources"
  static let filters = "reader.browse.home.filters"
  static let clearFilters = "reader.browse.home.clear-filters"
  static let anyTag = "reader.browse.home.any-tag"
  static let anyLanguage = "reader.browse.home.any-language"
  static let anyTime = "reader.browse.home.any-time"
  static let loading = "reader.browse.home.loading"
  static let failed = "reader.browse.home.failed"
  static let retry = "reader.browse.home.retry"
  static let noSources = "reader.browse.home.no-sources"
  static let noSourcesAdd = "reader.browse.home.no-sources-add"
  static let emptyMirror = "reader.browse.home.empty-mirror"
  static let emptyMirrorRefresh = "reader.browse.home.empty-mirror-refresh"
  static let noResults = "reader.browse.home.no-results"
  static let offline = "reader.browse.home.offline"
  static let stale = "reader.browse.home.stale"
  static let lastRefreshed = "reader.browse.home.last-refreshed"
  static let refreshing = "reader.browse.home.refreshing"
  static let recentSection = "reader.browse.home.recent"
  static let tagsSection = "reader.browse.home.tags"
  static let allSection = "reader.browse.home.all"
  static let resultsSection = "reader.browse.home.results"

  static let novelDownload = "reader.browse.novel.download"
  static let novelFollow = "reader.browse.novel.follow"
  static let novelOpen = "reader.browse.novel.open"
  static let novelProgress = "reader.browse.novel.progress"
  static let novelCancel = "reader.browse.novel.cancel"
  static let novelFailure = "reader.browse.novel.failure"
  static let novelRetry = "reader.browse.novel.retry"
  static let novelMissing = "reader.browse.novel.missing"
  static let novelLoading = "reader.browse.novel.loading"
  static let novelOnDevice = "reader.browse.novel.on-device"
  static let novelInLibrary = "reader.browse.novel.in-library"
  static let novelSource = "reader.browse.novel.source"
  static let novelAlertOK = "reader.browse.novel.alert-ok"
  static let novelReadFirst = "reader.browse.novel.read-first-chapter"
  static let novelReport = "reader.browse.novel.report"
  static let novelReportConfirm = "reader.browse.novel.report-confirm"
  static let novelReportCancel = "reader.browse.novel.report-cancel"
  static let novelReportContact = "reader.browse.novel.report-contact"
  static let novelAddedNotDownloaded = "reader.browse.novel.added-not-downloaded"

  static let sourceChipBase = "reader.browse.home.source"
  static let refreshFailureBase = "reader.browse.home.refresh-failure"
  static let openSourceBase = "reader.browse.home.open-source"
  static let tagBase = "reader.browse.home.tag"
  static let tagOptionBase = "reader.browse.home.tag-option"
  static let languageOptionBase = "reader.browse.home.language-option"
  static let recencyOptionBase = "reader.browse.home.recency-option"
  static let recentRowBase = "reader.browse.home.recent-novel"
  static let novelRowBase = "reader.browse.home.novel"
  static let resultRowBase = "reader.browse.home.result"
  static let novelTagBase = "reader.browse.novel.tag"

  static func sourceChip(_ source: UUID) -> String { "\(sourceChipBase).row.\(RowKey.make(source))" }
  static func openSource(_ source: UUID) -> String { "\(openSourceBase).row.\(RowKey.make(source))" }
  static func refreshFailure(_ source: UUID) -> String { "\(refreshFailureBase).row.\(RowKey.make(source))" }
  static func tag(_ tag: String) -> String { "\(tagBase).row.\(RowKey.make(tag))" }
  static func tagOption(_ tag: String) -> String { "\(tagOptionBase).row.\(RowKey.make(tag))" }
  static func languageOption(_ language: String) -> String { "\(languageOptionBase).row.\(RowKey.make(language))" }
  static func recencyOption(_ key: String) -> String { "\(recencyOptionBase).row.\(key)" }
  static func recentRow(source: UUID, novel: String) -> String { "\(recentRowBase).row.\(rowKey(source: source, novel: novel))" }
  static func novelRow(source: UUID, novel: String) -> String { "\(novelRowBase).row.\(rowKey(source: source, novel: novel))" }
  static func resultRow(source: UUID, novel: String) -> String { "\(resultRowBase).row.\(rowKey(source: source, novel: novel))" }
  static func novelTag(_ tag: String) -> String { "\(novelTagBase).row.\(RowKey.make(tag))" }

  /// One novel may be listed by two catalogs, so a row's key names both.
  static func rowKey(source: UUID, novel: String) -> String { "\(RowKey.make(source))-\(RowKey.make(novel))" }

  static let fixed: [String] = [
    addCatalog,
    refresh,
    allSources,
    filters,
    clearFilters,
    anyTag,
    anyLanguage,
    anyTime,
    loading,
    failed,
    retry,
    noSources,
    noSourcesAdd,
    emptyMirror,
    emptyMirrorRefresh,
    noResults,
    offline,
    stale,
    lastRefreshed,
    refreshing,
    recentSection,
    tagsSection,
    allSection,
    resultsSection,
    novelDownload,
    novelFollow,
    novelOpen,
    novelProgress,
    novelCancel,
    novelFailure,
    novelRetry,
    novelMissing,
    novelLoading,
    novelOnDevice,
    novelInLibrary,
    novelSource,
    novelAlertOK,
    novelReadFirst,
    novelReport,
    novelReportConfirm,
    novelReportCancel,
    novelReportContact,
    novelAddedNotDownloaded,
  ]
}
