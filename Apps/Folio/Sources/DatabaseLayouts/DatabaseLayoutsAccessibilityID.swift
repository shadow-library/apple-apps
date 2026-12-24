import Foundation

nonisolated enum DatabaseLayoutsAccessibilityID {
  static let empty = "folio.layouts.empty.title"
  static let emptySearch = "folio.layouts.empty.search"
  static let emptyFilter = "folio.layouts.empty.filter"
  static let emptyNewRow = "folio.layouts.empty.new-row"
  static let emptyClearSearch = "folio.layouts.empty.clear-search"
  static let emptyClearFilters = "folio.layouts.empty.clear-filters"

  static let menuRename = "folio.layouts.menu.rename"
  static let menuSelect = "folio.layouts.menu.select"
  static let menuInsertAbove = "folio.layouts.menu.insert-above"
  static let menuInsertBelow = "folio.layouts.menu.insert-below"
  static let menuMoveUp = "folio.layouts.menu.move-up"
  static let menuMoveDown = "folio.layouts.menu.move-down"
  static let menuMoveTo = "folio.layouts.menu.move-to"
  static let menuDates = "folio.layouts.menu.dates"
  static let menuDateToday = "folio.layouts.menu.date-today"

  static let groupNewRow = "folio.layouts.group.new-row"
  static let groupFoldAll = "folio.layouts.group.fold-all"
  static let groupUnfoldAll = "folio.layouts.group.unfold-all"

  static let tableAddProperty = "folio.layouts.table.add-property"
  static let tableMenuEdit = "folio.layouts.table.menu-edit"
  static let tableMenuCopy = "folio.layouts.table.menu-copy"
  static let tableMenuPaste = "folio.layouts.table.menu-paste"
  static let tableMenuClear = "folio.layouts.table.menu-clear"
  static let tableMenuFilter = "folio.layouts.table.menu-filter"
  static let tableColumnEdit = "folio.layouts.table.column-edit"
  static let tableColumnSortUp = "folio.layouts.table.column-sort-up"
  static let tableColumnSortDown = "folio.layouts.table.column-sort-down"
  static let tableColumnSortRemove = "folio.layouts.table.column-sort-remove"
  static let tableColumnFilter = "folio.layouts.table.column-filter"
  static let tableColumnGroup = "folio.layouts.table.column-group"
  static let tableColumnUngroup = "folio.layouts.table.column-ungroup"
  static let tableColumnCalculate = "folio.layouts.table.column-calculate"
  static let tableColumnInsertLeft = "folio.layouts.table.column-insert-left"
  static let tableColumnInsertRight = "folio.layouts.table.column-insert-right"
  static let tableColumnMoveLeft = "folio.layouts.table.column-move-left"
  static let tableColumnMoveRight = "folio.layouts.table.column-move-right"
  static let tableColumnWidth = "folio.layouts.table.column-width"
  static let tableColumnWider = "folio.layouts.table.column-wider"
  static let tableColumnNarrower = "folio.layouts.table.column-narrower"
  static let tableColumnResetWidth = "folio.layouts.table.column-reset-width"
  static let tableColumnWrap = "folio.layouts.table.column-wrap"
  static let tableColumnHide = "folio.layouts.table.column-hide"
  static let tableFilterChecked = "folio.layouts.table.filter-checked"
  static let tableFilterUnchecked = "folio.layouts.table.filter-unchecked"
  static let tableFilterEmpty = "folio.layouts.table.filter-empty"
  static let tableFilterNotEmpty = "folio.layouts.table.filter-not-empty"

  static let boardColumnLeft = "folio.layouts.board.column-left"
  static let boardColumnRight = "folio.layouts.board.column-right"
  static let boardColumnHide = "folio.layouts.board.column-hide"

  static let listSwipeTrash = "folio.layouts.list.swipe-trash"
  static let listSwipeDuplicate = "folio.layouts.list.swipe-duplicate"

  static let calendarMode = "folio.layouts.calendar.mode"
  static let calendarMonth = "folio.layouts.calendar.month"
  static let calendarWeek = "folio.layouts.calendar.week"
  static let calendarOptions = "folio.layouts.calendar.options"
  static let calendarPrevious = "folio.layouts.calendar.previous"
  static let calendarToday = "folio.layouts.calendar.today"
  static let calendarNext = "folio.layouts.calendar.next"
  static let calendarUndated = "folio.layouts.calendar.undated"
  static let calendarUndatedDone = "folio.layouts.calendar.undated-done"
  static let calendarNewRow = "folio.layouts.calendar.new-row"
  static let calendarMenuNewRow = "folio.layouts.calendar.menu-new-row"
  static let calendarMenuShowRows = "folio.layouts.calendar.menu-show-rows"

  static let timelineScale = "folio.layouts.timeline.scale"
  static let timelineOptions = "folio.layouts.timeline.options"
  static let timelineOwnLines = "folio.layouts.timeline.own-lines"
  static let timelineSharedLines = "folio.layouts.timeline.shared-lines"
  static let timelinePrevious = "folio.layouts.timeline.previous"
  static let timelineToday = "folio.layouts.timeline.today"
  static let timelineNext = "folio.layouts.timeline.next"
  static let timelineEarlier = "folio.layouts.timeline.earlier"
  static let timelineLater = "folio.layouts.timeline.later"
  static let timelineAdjustDone = "folio.layouts.timeline.adjust-done"
  static let timelineMenuShow = "folio.layouts.timeline.menu-show"
  static let timelineMenuAdjust = "folio.layouts.timeline.menu-adjust"

  static let fixed: [String] =
    [empty, emptySearch, emptyFilter, emptyNewRow, emptyClearSearch, emptyClearFilters] + menu + [groupNewRow, groupFoldAll, groupUnfoldAll] + table
    + [boardColumnLeft, boardColumnRight, boardColumnHide, listSwipeTrash, listSwipeDuplicate] + calendar + timeline

  private static let menu = [menuRename, menuSelect, menuInsertAbove, menuInsertBelow, menuMoveUp, menuMoveDown, menuMoveTo, menuDates, menuDateToday]
  private static let table =
    [tableAddProperty, tableMenuEdit, tableMenuCopy, tableMenuPaste, tableMenuClear, tableMenuFilter] + [
      tableColumnEdit, tableColumnSortUp, tableColumnSortDown, tableColumnSortRemove, tableColumnFilter, tableColumnGroup, tableColumnUngroup, tableColumnCalculate,
    ] + [
      tableColumnInsertLeft, tableColumnInsertRight, tableColumnMoveLeft, tableColumnMoveRight, tableColumnWidth, tableColumnWider, tableColumnNarrower,
      tableColumnResetWidth, tableColumnWrap, tableColumnHide,
    ] + [tableFilterChecked, tableFilterUnchecked, tableFilterEmpty, tableFilterNotEmpty]

  private static let calendar = [
    calendarMode, calendarMonth, calendarWeek, calendarOptions, calendarPrevious, calendarToday, calendarNext, calendarUndated, calendarUndatedDone, calendarNewRow,
    calendarMenuNewRow, calendarMenuShowRows,
  ]

  private static let timeline = [
    timelineScale, timelineOptions, timelineOwnLines, timelineSharedLines, timelinePrevious, timelineToday, timelineNext, timelineEarlier, timelineLater, timelineAdjustDone,
    timelineMenuShow,
    timelineMenuAdjust,
  ]

  static func menuGroup(_ key: String) -> String { "folio.layouts.menu.group.row.\(key)" }
  static func menuDate(_ key: String) -> String { "folio.layouts.menu.date.row.\(key)" }

  static func tableCell(_ row: String, _ field: String) -> String { "folio.layouts.table.cell.row.\(row).\(field)" }
  static func tableRowHandle(_ row: String) -> String { "folio.layouts.table.handle.row.\(row)" }
  static func tableRowMenu(_ row: String) -> String { "folio.layouts.table.row-menu.row.\(row)" }
  static func tableOpen(_ row: String) -> String { "folio.layouts.table.open.row.\(row)" }
  static func tableColumn(_ field: String) -> String { "folio.layouts.table.column.row.\(field)" }
  static func tableColumnMenu(_ field: String) -> String { "folio.layouts.table.column-menu.row.\(field)" }
  static func tableCalculate(_ field: String) -> String { "folio.layouts.table.calculate.row.\(field)" }
  static func tableCalculation(_ function: String) -> String { "folio.layouts.table.calculation.row.\(RowKey.name(function))" }
  static func tableGroup(_ group: String) -> String { "folio.layouts.table.group.row.\(group)" }
  static func tableNewRow(_ group: String) -> String { "folio.layouts.table.new-row.row.\(group)" }
  static func tableFilterOption(_ option: String) -> String { "folio.layouts.table.filter-option.row.\(option)" }

  static func boardColumnMenu(_ group: String) -> String { "folio.layouts.board.column-menu.row.\(group)" }
  static func boardAdd(_ group: String) -> String { "folio.layouts.board.add.row.\(group)" }
  static func boardNewRow(_ group: String) -> String { "folio.layouts.board.new-row.row.\(group)" }
  static func boardStrip(_ group: String) -> String { "folio.layouts.board.strip.row.\(group)" }
  static func boardShow(_ group: String) -> String { "folio.layouts.board.show.row.\(group)" }

  static func listRow(_ row: String) -> String { "folio.layouts.list.item.row.\(row)" }
  static func listOpen(_ row: String) -> String { "folio.layouts.list.open.row.\(row)" }
  static func listGroup(_ group: String) -> String { "folio.layouts.list.group.row.\(group)" }
  static func listNewRow(_ group: String) -> String { "folio.layouts.list.new-row.row.\(group)" }

  static func galleryGroup(_ group: String) -> String { "folio.layouts.gallery.group.row.\(group)" }
  static func galleryNewRow(_ group: String) -> String { "folio.layouts.gallery.new-row.row.\(group)" }

  static func calendarDay(_ day: String) -> String { "folio.layouts.calendar.day.row.\(day)" }
  static func calendarMore(_ day: String) -> String { "folio.layouts.calendar.more.row.\(day)" }
  static func calendarBar(_ row: String) -> String { "folio.layouts.calendar.bar.row.\(row)" }
  static func calendarListRow(_ row: String) -> String { "folio.layouts.calendar.item.row.\(row)" }
  static func calendarPlace(_ row: String) -> String { "folio.layouts.calendar.place.row.\(row)" }

  static func timelineScale(_ scale: String) -> String { "folio.layouts.timeline.scale.row.\(scale)" }
  static func timelineGroup(_ group: String) -> String { "folio.layouts.timeline.group.row.\(group)" }
  static func timelineNewRow(_ group: String) -> String { "folio.layouts.timeline.new-row.row.\(group)" }
  static func timelineRow(_ row: String) -> String { "folio.layouts.timeline.item.row.\(row)" }
  static func timelineBar(_ row: String) -> String { "folio.layouts.timeline.bar.row.\(row)" }
  static func timelineJump(_ row: String) -> String { "folio.layouts.timeline.jump.row.\(row)" }

  static func card(_ row: String) -> String { "folio.layouts.card.item.row.\(row)" }
}
