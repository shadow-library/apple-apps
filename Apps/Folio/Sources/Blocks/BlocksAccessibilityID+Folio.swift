import FolioCore

extension BlocksAccessibilityID {
  static func part(_ part: Part, _ block: BlockID) -> String { Self.part(part, RowKey.make(block.uuid)) }

  static func text(_ place: TextPlace) -> String {
    switch place {
    case .text(let block): part(.text, block)
    case .caption(let block): part(.caption, block)
    case .cell(let row, let column): cell(row: RowKey.make(row.uuid), column: RowKey.make(column))
    }
  }

  static func tableRow(_ row: BlockID) -> String { tableRow(RowKey.make(row.uuid)) }
  static func tableColumn(_ table: BlockID, _ column: String) -> String { tableColumn(RowKey.make(table.uuid), RowKey.make(column)) }
  static func columnBorder(_ table: BlockID, _ column: String) -> String { columnBorder(RowKey.make(table.uuid), RowKey.make(column)) }
  static func heading(_ contents: BlockID, _ heading: BlockID) -> String { Self.heading(RowKey.make(contents.uuid), RowKey.make(heading.uuid)) }
  static func pageChoice(_ page: PageID) -> String { pageChoice(RowKey.make(page.uuid)) }
  static func reusable(_ template: TemplateID) -> String { reusable(RowKey.make(template.uuid)) }
}
