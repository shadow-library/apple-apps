import Foundation

nonisolated enum SearchAccessibilityID {
  static let placeholderTitle = "reader.search.placeholder.title"

  static let scope = "reader.search.home.scope"
  static let scopeLibrary = "reader.search.home.scope-library"
  static let scopeCatalogs = "reader.search.home.scope-catalogs"
  static let prompt = "reader.search.home.prompt"
  static let recentSection = "reader.search.home.recent"
  static let clearRecent = "reader.search.home.clear-recent"
  static let loading = "reader.search.home.loading"
  static let noResults = "reader.search.home.no-results"
  static let failed = "reader.search.home.failed"
  static let truncated = "reader.search.home.truncated"
  static let resultCount = "reader.search.home.result-count"
  static let indexStatus = "reader.search.home.index-status"
  static let rebuild = "reader.search.home.rebuild"
  static let rebuildProgress = "reader.search.home.rebuild-progress"
  static let rebuildFailure = "reader.search.home.rebuild-failure"
  static let noCatalogs = "reader.search.home.no-catalogs"

  static let recentRowBase = "reader.search.home.recent-search"
  static let groupRowBase = "reader.search.home.novel"
  static let passageRowBase = "reader.search.home.passage"
  static let catalogRowBase = "reader.search.home.catalog-novel"

  static func recentRow(_ text: String) -> String { "\(recentRowBase).row.\(RowKey.make(text))" }
  static func groupRow(novel: String) -> String { "\(groupRowBase).row.\(RowKey.make(novel))" }
  static func passageRow(novel: String, chapter: String, paragraph: Int) -> String {
    "\(passageRowBase).row.\(RowKey.make(novel))-\(RowKey.make(chapter))-\(paragraph)"
  }
  static func catalogRow(source: UUID, novel: String) -> String { "\(catalogRowBase).row.\(RowKey.make(source))-\(RowKey.make(novel))" }

  static let fixed: [String] = [
    placeholderTitle,
    scope,
    scopeLibrary,
    scopeCatalogs,
    prompt,
    recentSection,
    clearRecent,
    loading,
    noResults,
    failed,
    truncated,
    resultCount,
    indexStatus,
    rebuild,
    rebuildProgress,
    rebuildFailure,
    noCatalogs,
  ]
}
