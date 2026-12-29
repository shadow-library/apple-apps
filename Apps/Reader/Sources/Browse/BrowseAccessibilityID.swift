import Foundation

nonisolated enum BrowseAccessibilityID {
  static let addCatalog = "reader.browse.home.add-catalog"
  static let refresh = "reader.browse.home.refresh"
  static let allSources = "reader.browse.home.all-sources"
  static let filters = "reader.browse.home.filters"
  static let clearFilters = "reader.browse.home.clear-filters"
  static let shownCount = "reader.browse.home.shown-count"
  static let showMore = "reader.browse.home.show-more"
  static let moreFailure = "reader.browse.home.more-failure"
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
  static let genresSection = "reader.browse.home.genres"
  static let tagsSection = "reader.browse.home.tags"
  static let allSection = "reader.browse.home.all"
  static let resultsSection = "reader.browse.home.results"

  static let filterCancel = "reader.browse.filters.cancel"
  static let filterApply = "reader.browse.filters.apply"
  static let filterSort = "reader.browse.filters.sort"
  static let filterStatus = "reader.browse.filters.status"
  static let filterKind = "reader.browse.filters.kind"
  static let filterLength = "reader.browse.filters.length"
  static let filterLanguage = "reader.browse.filters.language"
  static let filterRecency = "reader.browse.filters.recency"
  static let filterTagSearch = "reader.browse.filters.tag-search"

  static let novelDownload = "reader.browse.novel.download"
  static let novelFollow = "reader.browse.novel.follow"
  static let novelOpen = "reader.browse.novel.open"
  static let novelProgress = "reader.browse.novel.progress"
  static let novelCancel = "reader.browse.novel.cancel"
  static let novelFailure = "reader.browse.novel.failure"
  static let novelRetry = "reader.browse.novel.retry"
  static let novelUpdate = "reader.browse.novel.update"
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
  static let tagOptionBase = "reader.browse.filters.tag-option"
  static let languageOptionBase = "reader.browse.filters.language-option"
  static let recencyOptionBase = "reader.browse.filters.recency-option"
  static let genreBase = "reader.browse.home.genre"
  static let activeFilterBase = "reader.browse.home.active-filter"
  static let genreOptionBase = "reader.browse.filters.genre-option"
  static let sortOptionBase = "reader.browse.filters.sort-option"
  static let statusOptionBase = "reader.browse.filters.status-option"
  static let kindOptionBase = "reader.browse.filters.kind-option"
  static let lengthOptionBase = "reader.browse.filters.length-option"
  static let recentRowBase = "reader.browse.home.recent-novel"
  static let novelRowBase = "reader.browse.home.novel"
  static let resultRowBase = "reader.browse.home.result"
  static let novelGenreBase = "reader.browse.novel.genre"
  static let novelTagBase = "reader.browse.novel.tag"

  static func sourceChip(_ source: UUID) -> String { "\(sourceChipBase).row.\(RowKey.make(source))" }
  static func openSource(_ source: UUID) -> String { "\(openSourceBase).row.\(RowKey.make(source))" }
  static func refreshFailure(_ source: UUID) -> String { "\(refreshFailureBase).row.\(RowKey.make(source))" }
  static func tag(_ tag: String) -> String { "\(tagBase).row.\(RowKey.make(tag))" }
  static func tagOption(_ tag: String) -> String { "\(tagOptionBase).row.\(RowKey.make(tag))" }
  static func languageOption(_ language: String) -> String { "\(languageOptionBase).row.\(RowKey.make(language))" }
  static func genre(_ genre: String) -> String { "\(genreBase).row.\(RowKey.make(genre))" }
  static func genreOption(_ genre: String) -> String { "\(genreOptionBase).row.\(RowKey.make(genre))" }
  static func activeFilter(_ key: String) -> String { "\(activeFilterBase).row.\(RowKey.make(key))" }
  static func sortOption(_ key: String) -> String { "\(sortOptionBase).row.\(key)" }
  static func statusOption(_ key: String) -> String { "\(statusOptionBase).row.\(key)" }
  static func kindOption(_ key: String) -> String { "\(kindOptionBase).row.\(key)" }
  static func lengthOption(_ key: String) -> String { "\(lengthOptionBase).row.\(key)" }
  static func recencyOption(_ key: String) -> String { "\(recencyOptionBase).row.\(key)" }
  static func recentRow(source: UUID, novel: String) -> String { "\(recentRowBase).row.\(rowKey(source: source, novel: novel))" }
  static func novelRow(source: UUID, novel: String) -> String { "\(novelRowBase).row.\(rowKey(source: source, novel: novel))" }
  static func resultRow(source: UUID, novel: String) -> String { "\(resultRowBase).row.\(rowKey(source: source, novel: novel))" }
  static func novelGenre(_ genre: String) -> String { "\(novelGenreBase).row.\(RowKey.make(genre))" }
  static func novelTag(_ tag: String) -> String { "\(novelTagBase).row.\(RowKey.make(tag))" }

  /// One novel may be listed by two catalogs, so a row's key names both.
  static func rowKey(source: UUID, novel: String) -> String { "\(RowKey.make(source))-\(RowKey.make(novel))" }

  static let fixed: [String] = [
    addCatalog,
    refresh,
    allSources,
    filters,
    clearFilters,
    shownCount,
    showMore,
    moreFailure,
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
    genresSection,
    tagsSection,
    allSection,
    resultsSection,
    filterCancel,
    filterApply,
    filterSort,
    filterStatus,
    filterKind,
    filterLength,
    filterLanguage,
    filterRecency,
    filterTagSearch,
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
