import Foundation

nonisolated enum SearchAccessibilityID {
  static let field = "folio.search.results.field"
  static let clearText = "folio.search.results.clear-text"
  static let newWindow = "folio.search.results.new-window"
  static let newWindowItem = "folio.search.results.new-window-item"
  static let list = "folio.search.results.list"
  static let count = "folio.search.results.count"
  static let partial = "folio.search.results.partial"
  static let empty = "folio.search.results.empty"
  static let failed = "folio.search.results.failed"
  static let tryAgain = "folio.search.results.try-again"
  static let more = "folio.search.results.more"
  static let moreTryAgain = "folio.search.results.more-try-again"
  static let emptyClearFilters = "folio.search.results.empty-clear-filters"
  static let emptyWholeWorkspace = "folio.search.results.empty-whole-workspace"

  static let scope = "folio.search.filters.scope"
  static let scopeWorkspace = "folio.search.filters.scope-workspace"
  static let scopeChoose = "folio.search.filters.scope-choose"
  static let kind = "folio.search.filters.kind"
  static let kindAny = "folio.search.filters.kind-any"
  static let tags = "folio.search.filters.tags"
  static let age = "folio.search.filters.age"
  static let titlesOnly = "folio.search.filters.titles-only"
  static let moreFilters = "folio.search.filters.more"
  static let favorites = "folio.search.filters.favorites"
  static let trash = "folio.search.filters.trash"
  static let templates = "folio.search.filters.templates"
  static let clearFilters = "folio.search.filters.clear"

  static let tagField = "folio.search.tags.field"
  static let tagClear = "folio.search.tags.clear"
  static let tagDone = "folio.search.tags.done"
  static let tagTryAgain = "folio.search.tags.try-again"

  static let scopeCancel = "folio.search.scope-picker.cancel"
  static let scopeConfirm = "folio.search.scope-picker.confirm"

  static let recentClear = "folio.search.recent.clear"

  static let palette = "folio.search.palette.panel"
  static let paletteField = "folio.search.palette.field"
  static let paletteClose = "folio.search.palette.close"
  static let paletteNewWindow = "folio.search.palette.new-window"
  static let paletteList = "folio.search.palette.list"
  static let paletteFailed = "folio.search.palette.failed"

  static func kind(_ key: String) -> String { "folio.search.filters.kind.row.\(key)" }
  static func age(_ key: String) -> String { "folio.search.filters.age.row.\(key)" }
  static func recent(_ text: String) -> String { "folio.search.recent.search.row.\(RowKey.make(text))" }
  static func forgetRecent(_ text: String) -> String { "folio.search.recent.remove.row.\(RowKey.make(text))" }
  static func tip(_ key: String) -> String { "folio.search.tips.tip.row.\(key)" }

  static let fixed: [String] = [
    field, clearText, newWindow, newWindowItem, list, count, partial, empty, failed, tryAgain, more, moreTryAgain, emptyClearFilters, emptyWholeWorkspace, scope, scopeWorkspace,
    scopeChoose, kind,
    kindAny, tags, age, titlesOnly, moreFilters, favorites, trash, templates, clearFilters, tagField, tagClear, tagDone, tagTryAgain, scopeCancel, scopeConfirm, recentClear,
    palette,
    paletteField, paletteClose, paletteNewWindow, paletteList, paletteFailed,
  ]
}
