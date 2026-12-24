import FolioCore
import ShadowStore

extension LibraryAccessibilityID {
  static func outlinePage(_ page: PageID) -> String { "folio.library.sidebar.page.row.\(RowKey.make(page.text))" }
  static func outlineExpand(_ page: PageID) -> String { "folio.library.sidebar.expand.row.\(RowKey.make(page.text))" }
  static func outlineAdd(_ page: PageID) -> String { "folio.library.sidebar.add.row.\(RowKey.make(page.text))" }
  static func favorite(_ page: PageID) -> String { "folio.library.sidebar.favorite.row.\(RowKey.make(page.text))" }
  static func recent(_ page: PageID) -> String { "folio.library.sidebar.recent.row.\(RowKey.make(page.text))" }
  static func homeCard(_ page: PageID) -> String { "folio.library.home.card.row.\(RowKey.make(page.text))" }
  static func homeToday(_ page: PageID) -> String { "folio.library.home.today.row.\(RowKey.make(page.text))" }
  static func homeFavorite(_ page: PageID) -> String { "folio.library.home.favorite.row.\(RowKey.make(page.text))" }
  static func homeEdited(_ page: PageID) -> String { "folio.library.home.edited.row.\(RowKey.make(page.text))" }
  static func taggedPage(_ page: PageID) -> String { "folio.library.tag.page.row.\(RowKey.make(page.text))" }
  static func trashRow(_ page: PageID) -> String { "folio.library.trash.page.row.\(RowKey.make(page.text))" }
  static func trashRestore(_ page: PageID) -> String { "folio.library.trash.restore.row.\(RowKey.make(page.text))" }
  static func trashDelete(_ page: PageID) -> String { "folio.library.trash.delete.row.\(RowKey.make(page.text))" }
  static func pickerExpand(_ page: PageID) -> String { "folio.library.picker.expand.row.\(RowKey.make(page.text))" }

  static func tag(_ tag: TagID) -> String { "folio.library.sidebar.tag.row.\(RowKey.make(tag.text))" }
  static func chip(_ tag: TagID) -> String { "folio.library.page-tags.chip.row.\(RowKey.make(tag.text))" }
  static func mergeTagRow(_ tag: TagID) -> String { "folio.library.tag-merge.tag.row.\(RowKey.make(tag.text))" }
  static func manageTagsRow(_ tag: TagID) -> String { "folio.library.tags.tag.row.\(RowKey.make(tag.text))" }
  static func manageTagsMore(_ tag: TagID) -> String { "folio.library.tags.more.row.\(RowKey.make(tag.text))" }

  static func pickerRow(_ container: PageContainer) -> String { "folio.library.picker.place.row.\(container.parent.map { RowKey.make($0.text) } ?? "workspace")" }

  static func tagSuggestion(_ row: TagSuggestions.Row) -> String { "folio.library.page-tags.suggestion.row.\(RowKey.make(row.id))" }

  /// A picture has none to be found by: it stands in no list of icons.
  static func icon(_ icon: PageIcon) -> String {
    switch icon {
    case .emoji(let text): "folio.library.icon.emoji.row.\(RowKey.make(text))"
    case .symbol(let name, _): "folio.library.icon.symbol.row.\(RowKey.make(name))"
    case .image, .unsupported: "folio.library.icon.picture.row.current"
    }
  }
}
