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

  static func card(_ row: PageID) -> String { card(RowKey.make(row.uuid)) }
}
