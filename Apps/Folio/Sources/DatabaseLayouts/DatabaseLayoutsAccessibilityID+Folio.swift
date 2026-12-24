import FolioCore
import Foundation

nonisolated extension DatabaseLayoutsAccessibilityID {
  static func menuGroup(_ key: RowGroup.Key) -> String { menuGroup(RowKey.make(key.text)) }

  static func tableCell(_ row: PageID, _ field: FieldKey) -> String { tableCell(RowKey.make(row.uuid), RowKey.make(field.text)) }
  static func tableRowHandle(_ row: PageID) -> String { tableRowHandle(RowKey.make(row.uuid)) }
  static func tableRowMenu(_ row: PageID) -> String { tableRowMenu(RowKey.make(row.uuid)) }
  static func tableOpen(_ row: PageID) -> String { tableOpen(RowKey.make(row.uuid)) }
  static func tableColumn(_ field: FieldKey) -> String { tableColumn(RowKey.make(field.text)) }
  static func tableColumnMenu(_ field: FieldKey) -> String { tableColumnMenu(RowKey.make(field.text)) }
  static func tableCalculate(_ field: FieldKey) -> String { tableCalculate(RowKey.make(field.text)) }
  static func tableGroup(_ key: RowGroup.Key) -> String { tableGroup(RowKey.make(key.text)) }
  static func tableNewRow(_ key: RowGroup.Key?) -> String { tableNewRow(RowKey.make(key?.text ?? "all")) }
  static func tableFilterOption(_ option: OptionID) -> String { tableFilterOption(RowKey.make(option.uuid)) }

  static func boardColumnMenu(_ key: RowGroup.Key) -> String { boardColumnMenu(RowKey.make(key.text)) }
  static func boardAdd(_ key: RowGroup.Key) -> String { boardAdd(RowKey.make(key.text)) }
  static func boardNewRow(_ key: RowGroup.Key) -> String { boardNewRow(RowKey.make(key.text)) }
  static func boardStrip(_ key: RowGroup.Key) -> String { boardStrip(RowKey.make(key.text)) }
  static func boardShow(_ key: RowGroup.Key) -> String { boardShow(RowKey.make(key.text)) }

  static func listRow(_ row: PageID) -> String { listRow(RowKey.make(row.uuid)) }
  static func listOpen(_ row: PageID) -> String { listOpen(RowKey.make(row.uuid)) }
  static func listGroup(_ key: RowGroup.Key) -> String { listGroup(RowKey.make(key.text)) }
  static func listNewRow(_ key: RowGroup.Key?) -> String { listNewRow(RowKey.make(key?.text ?? "all")) }

  static func galleryGroup(_ key: RowGroup.Key) -> String { galleryGroup(RowKey.make(key.text)) }
  static func galleryNewRow(_ key: RowGroup.Key?) -> String { galleryNewRow(RowKey.make(key?.text ?? "all")) }

  static func calendarDay(_ day: CivilDate) -> String { calendarDay(day.description) }
  static func calendarMore(_ day: CivilDate) -> String { calendarMore(day.description) }
  static func calendarBar(_ row: PageID) -> String { calendarBar(RowKey.make(row.uuid)) }
  static func calendarListRow(_ row: PageID) -> String { calendarListRow(RowKey.make(row.uuid)) }
  static func calendarPlace(_ row: PageID) -> String { calendarPlace(RowKey.make(row.uuid)) }

  static func timelineGroup(_ key: RowGroup.Key) -> String { timelineGroup(RowKey.make(key.text)) }
  static func timelineNewRow(_ key: RowGroup.Key?) -> String { timelineNewRow(RowKey.make(key?.text ?? "all")) }
  static func timelineRow(_ row: PageID) -> String { timelineRow(RowKey.make(row.uuid)) }
  static func timelineBar(_ row: PageID) -> String { timelineBar(RowKey.make(row.uuid)) }
  static func timelineJump(_ row: PageID) -> String { timelineJump(RowKey.make(row.uuid)) }

  static func card(_ row: PageID) -> String { card(RowKey.make(row.uuid)) }
}
