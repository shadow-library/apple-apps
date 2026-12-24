import Foundation

nonisolated enum BlocksAccessibilityID {
  static let insertAtEnd = "folio.blocks.page.insert-at-end"
  static let progress = "folio.blocks.page.progress"
  static let progressStop = "folio.blocks.page.progress-stop"
  static let problemOK = "folio.blocks.page.problem-ok"

  static let selectBar = "folio.blocks.select.bar"
  static let selectCount = "folio.blocks.select.count"
  static let selectAll = "folio.blocks.select.all"
  static let selectCopy = "folio.blocks.select.copy"
  static let selectDuplicate = "folio.blocks.select.duplicate"
  static let selectMoveUp = "folio.blocks.select.move-up"
  static let selectMoveDown = "folio.blocks.select.move-down"
  static let selectDelete = "folio.blocks.select.delete"
  static let selectMore = "folio.blocks.select.more"
  static let selectDone = "folio.blocks.select.done"

  static let addressField = "folio.blocks.address.field"
  static let addressTitle = "folio.blocks.address.title"
  static let addressSummary = "folio.blocks.address.summary"
  static let addressCancel = "folio.blocks.address.cancel"
  static let addressSave = "folio.blocks.address.save"

  static let linkField = "folio.blocks.link.field"
  static let linkCancel = "folio.blocks.link.cancel"
  static let linkSave = "folio.blocks.link.save"
  static let linkRemove = "folio.blocks.link.remove"

  static let pageField = "folio.blocks.page-choice.field"
  static let pageCancel = "folio.blocks.page-choice.cancel"
  static let pageEmpty = "folio.blocks.page-choice.empty"
  static let pageFailure = "folio.blocks.page-choice.failure"
  static let pageTryAgain = "folio.blocks.page-choice.try-again"
  static let dateCancel = "folio.blocks.date.cancel"
  static let dateInsert = "folio.blocks.date.insert"
  static let iconCancel = "folio.blocks.icon.cancel"
  static let iconSave = "folio.blocks.icon.save"
  static let conditionCancel = "folio.blocks.condition.cancel"
  static let conditionSave = "folio.blocks.condition.save"
  static let conditionEmpty = "folio.blocks.condition.empty"
  static let reusableCancel = "folio.blocks.reusable.cancel"
  static let reusableMode = "folio.blocks.reusable.mode"
  static let reusableEmpty = "folio.blocks.reusable.empty"
  static let reusableFailure = "folio.blocks.reusable.failure"
  static let reusableError = "folio.blocks.reusable.error"
  static let reusableTryAgain = "folio.blocks.reusable.try-again"

  static let fixed: [String] = [
    insertAtEnd, progress, progressStop, problemOK, selectBar, selectCount, selectAll, selectCopy, selectDuplicate, selectMoveUp, selectMoveDown,
    selectDelete, selectMore, selectDone, addressField, addressTitle, addressSummary, addressCancel, addressSave, linkField, linkCancel, linkSave, linkRemove, pageField,
    pageCancel, pageEmpty,
    pageFailure, pageTryAgain, dateCancel, dateInsert, iconCancel, iconSave, conditionCancel, conditionSave, conditionEmpty, reusableCancel, reusableMode, reusableEmpty,
    reusableFailure, reusableError, reusableTryAgain,
  ]

  /// One part of a block; `block` is its row key.
  static func part(_ part: Part, _ block: String) -> String { "folio.blocks.line.\(part.rawValue).row.\(block)" }

  enum Part: String, CaseIterable {
    case line, text, caption, handle, insert, check, fold, icon, language, wrap, copy, resize, divider, open, tryAgain = "try-again", inside, contents, table
    case addRow = "add-row"
    case addColumn = "add-column"
    case size, share, edit, unlink, rule, database, choose, select
  }

  /// An entry of a block's menu, by its stable name.
  static func menu(_ item: String) -> String { "folio.blocks.menu.row.\(item)" }
  /// A command of an insert menu, by the id the slash menu knows it by.
  static func insert(_ command: String) -> String { "folio.blocks.insert.row.\(command)" }
  static func cell(row: String, column: String) -> String { "folio.blocks.table.cell.row.\(row).\(column)" }
  static func tableRow(_ row: String) -> String { "folio.blocks.table.row-menu.row.\(row)" }
  static func tableColumn(_ table: String, _ column: String) -> String { "folio.blocks.table.column-menu.row.\(table).\(column)" }
  static func columnBorder(_ table: String, _ column: String) -> String { "folio.blocks.table.column-border.row.\(table).\(column)" }
  static func heading(_ contents: String, _ heading: String) -> String { "folio.blocks.contents.heading.row.\(contents).\(heading)" }
  static func pageChoice(_ page: String) -> String { "folio.blocks.page-choice.choice.row.\(page)" }
  static func reusable(_ template: String) -> String { "folio.blocks.reusable.choice.row.\(template)" }
}
