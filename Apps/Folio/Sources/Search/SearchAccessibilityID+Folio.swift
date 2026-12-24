import FolioCore

nonisolated extension SearchAccessibilityID {
  static func scope(_ page: PageID) -> String { "folio.search.filters.scope.row.\(RowKey.make(page.uuid))" }
  static func tag(_ tag: TagID) -> String { "folio.search.tags.tag.row.\(RowKey.make(tag.uuid))" }
  static func hit(_ page: PageID) -> String { "folio.search.results.page.row.\(RowKey.make(page.uuid))" }
  static func match(_ target: SearchTarget) -> String { "folio.search.results.match.row.\(RowKey.make(target.id))" }
  static func paletteRow(_ item: PaletteItem) -> String { "folio.search.palette.result.row.\(RowKey.make(item.id))" }
}
